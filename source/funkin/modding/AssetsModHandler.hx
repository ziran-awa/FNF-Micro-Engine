package funkin.modding;

import funkin.modding.ModRegistry;
import funkin.ui.notifications.NotificationCenter;
import funkin.ui.notifications.NotificationKind;

#if sys
import sys.FileSystem;
#end

/**
 * 索引文件 `data/assetsmods.json` 的一条记录。
 *
 * 索引是**内置**的一张表（只有几 KB），写的是「第 N 周需要哪些扩展角色、由哪个包提供」。
 * 角色本身不在内置资源里，但「谁应该提供它」这件事实必须在，否则包没装时游戏没有任何线索，
 * 玩家只会看到「角色不见了」。
 */
typedef AssetsModIndexEntry =
{
  /** 包 id，和包的目录名一起去重（默认与目录名相同）。 */
  var id:String;

  /** `mods/` 下的目录名。 */
  var dir:String;

  /** 这张表属于哪一周（`week1`…`weekend1`、`sserafim`）。 */
  var week:String;

  /** 显示名。 */
  var name:String;

  /** 是否是「游戏跑起来必需」的包。内置资源永远不算包，所以这里恒为 `false`。 */
  var essential:Bool;

  /** 本包提供的角色 id。 */
  var characters:Array<String>;

  /** 需要一起启用的其它包 id（多个角色共用一个图集时会出现）。 */
  var requires:Array<String>;
}

/**
 * 一个已安装的资源扩展包（`mods/<dir>/assetsmod.json`）的运行时视图。
 */
typedef AssetsModPack =
{
  var id:String;
  var dirName:String;
  var week:String;
  var name:String;
  var author:String;
  var version:String;
  var essential:Bool;
  var characters:Array<String>;
  var requires:Array<String>;

  /** 目录里有 `assetsmod.json`。 */
  var installed:Bool;

  /** 玩家没有在「模组」里关掉它。 */
  var enabled:Bool;

  /** 绝对路径，未安装时为 `null`。 */
  var path:Null<String>;
}

/**
 * **AssetsMod** —— 本引擎自有的资源扩展包格式，独立于 Psych / Codename / V-Slice。
 *
 * ## 它解决什么问题
 *
 * 内置资源里曾经什么都有：UI、字体、舞台、以及每一周的角色立绘。角色图集是最大的一块
 * （`assets/shared/images/characters` 107MB），但**只有玩到那一周才用得上**。把它们拆成按周
 * 独立的包之后，内置资源只剩「跑起来必需」的部分，装不装扩展包都能进游戏。
 *
 * ## 格式
 *
 * ```
 * mods/assetsmod-week2/
 *   assetsmod.json          ← 唯一判据，有它就一定是 AssetsMod
 *   data/characters/*.json  ← 与内置资源同样的路径，Polymod 合并后 assetPath 不用改
 *   shared/images/characters/...   ← 角色的 Sparrow / Animate 图集
 * ```
 *
 * `assetsmod.json`：
 *
 * ```json
 * {
 *   "format": "assetsmod",
 *   "formatVersion": 1,
 *   "id": "week2",
 *   "week": "week2",
 *   "name": "第 2 周 · 幽灵古宅",
 *   "author": "…",
 *   "version": "1.0.0",
 *   "essential": false,
 *   "characters": ["spooky", "monster"],
 *   "requires": []
 * }
 * ```
 *
 * `essential` **必须是 `false`**：内置资源（UI、角色选择、舞台/背景、字体、图标）永远不进包，
 * 包里出现 `data/stages`、`data/ui`、`images/`（非 `characters/`）之类的目录会被
 * {@link validatePack} 报出来。这条约束是「装了包能玩、不装包也能玩」的唯一保证。
 *
 * ## 和内核的关系
 *
 * 分类发生在 {@link ModRegistry.readMod()}（只认 `assetsmod.json`），资源合并仍然交给 Polymod
 * ——包里的 `data/` 与 `shared/images/` 会落进同一个资源池，所以 `CharacterDataParser`、
 * `Paths.getSparrowAtlas`、`FlxAnimateFrames` 一行都不用改。取不到角色时由
 * {@link explainMissingCharacter} 给出「是哪个包、该开还是该装」的可执行提示。
 *
 * @see ModFormat.AssetsMod
 * @see ModRegistry
 */
class AssetsModHandler
{
  /**
   * 资源包的清单文件名。故意与 `pack.json` / `_polymod_meta.json` 都不同，
   * 这样它不会被任何第三方引擎的判据误认，反过来说也不可能被当成别的格式。
   */
  public static inline final MANIFEST_FILE:String = 'assetsmod.json';

  /** 索引文件的资源键（`assets/data/assetsmods.json`）。 */
  public static inline final INDEX_KEY:String = 'assetsmods';

  /** 清单里 `format` 字段的合法值。 */
  public static inline final FORMAT_ID:String = 'assetsmod';

  /** 资源包目录名的推荐前缀，`ensureVSliceMetadataFor()` 之外的代码没有必要依赖它。 */
  public static inline final DIR_PREFIX:String = 'assetsmod-';

  static var indexCache:Null<Array<AssetsModIndexEntry>> = null;
  static var packCache:Null<Array<AssetsModPack>> = null;

  /**
   * 清空索引与包列表缓存。
   *
   * 唯一入口是 `ModRegistry.refresh()`（装/卸模组、打开模组菜单都会走到），
   * 所以这里不需要监听任何信号。
   */
  public static function clearCache():Void
  {
    indexCache = null;
    packCache = null;
  }

  /* ===================== 索引 ===================== */

  /**
   * 读内置的 `data/assetsmods.json`。
   *
   * 这个文件在**内置资源**里，所以即使一个包都没装也能读出来 —— 它是「本该有这些包」的声明。
   * 解析失败只意味着没有声明（老版本资源目录），不是错误。
   */
  public static function index():Array<AssetsModIndexEntry>
  {
    var cached:Null<Array<AssetsModIndexEntry>> = indexCache;
    if (cached != null) return cached;

    var result:Array<AssetsModIndexEntry> = [];

    try
    {
      var raw:Null<String> = openfl.utils.Assets.getText(funkin.Paths.json(INDEX_KEY));
      if (raw != null && StringTools.trim(raw).length > 0)
      {
        var parsed:Null<Dynamic> = funkin.modding.PsychJson.parse(raw);
        var list:Null<Dynamic> = parsed == null ? null : Reflect.field(parsed, 'packs');
        if (list != null && Std.isOfType(list, Array))
        {
          for (item in (list:Array<Dynamic>))
          {
            if (item == null) continue;

            var id:String = field(item, 'id', '');
            if (id.length == 0) continue;

            var dir:String = field(item, 'dir', '');
            if (dir.length == 0) dir = DIR_PREFIX + id;

            result.push({
              id: id,
              dir: dir,
              week: field(item, 'week', ''),
              name: field(item, 'name', id),
              essential: boolField(item, 'essential', false),
              characters: stringArray(item, 'characters'),
              requires: stringArray(item, 'requires')
            });
          }
        }
      }
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[AssetsMod] Could not read ${INDEX_KEY}.json: $e');
      result = [];
    }

    indexCache = result;
    return result;
  }

  /* ===================== 已安装的包 ===================== */

  /**
   * 索引里声明的每一周扩展包，附带「装了没 / 开了没」。
   *
   * 判断依赖 `ModRegistry`：分类已经在 `readMod()` 里做过了，这里绝不能自己再扫一遍目录，
   * 否则一个包在「已安装列表」和「资源包列表」里可能显示成两种状态。
   */
  public static function packs():Array<AssetsModPack>
  {
    var cached:Null<Array<AssetsModPack>> = packCache;
    if (cached != null) return cached;

    var result:Array<AssetsModPack> = [];

    for (entry in index())
    {
      var info:Null<ModInfo> = ModRegistry.get(entry.dir);
      var manifest:Null<Dynamic> = readManifest(entry.dir);

      var installed:Bool = info != null && info.format == ModFormat.AssetsMod;
      var path:Null<String> = installed ? packDirectory(entry.dir) : null;

      result.push({
        id: entry.id,
        dirName: entry.dir,
        week: entry.week,
        name: mergedString(manifest, 'name', entry.name),
        author: mergedString(manifest, 'author', ''),
        version: mergedString(manifest, 'version', ''),
        essential: installed ? boolField(manifest, 'essential', entry.essential) : entry.essential,
        // 清单是权威：作者可能在包里加了角色，索引是内置的、装包时就冻结了。
        characters: installed ? nonEmpty(stringArray(manifest, 'characters'), entry.characters) : entry.characters,
        requires: installed ? nonEmpty(stringArray(manifest, 'requires'), entry.requires) : entry.requires,
        installed: installed,
        enabled: installed && ModRegistry.isEnabled(entry.dir),
        path: path
      });
    }

    packCache = result;
    return result;
  }

  /** 已安装（不管开没开）的资源包目录名。 */
  public static function installedDirs():Array<String>
  {
    var result:Array<String> = [];
    for (pack in packs())
    {
      if (pack.installed) result.push(pack.dirName);
    }
    return result;
  }

  /** 已启用（装了且没被关掉）的资源包目录名。 */
  public static function enabledDirs():Array<String>
  {
    var result:Array<String> = [];
    for (pack in packs())
    {
      if (pack.installed && pack.enabled) result.push(pack.dirName);
    }
    return result;
  }

  /** 某一个包，按 id 或目录名查（两者默认相同）。 */
  public static function get(idOrDir:String):Null<AssetsModPack>
  {
    if (idOrDir == null) return null;
    for (pack in packs())
    {
      if (pack.id == idOrDir || pack.dirName == idOrDir) return pack;
    }
    return null;
  }

  /** 某一周对应的包，例如 `week2`。 */
  public static function packForWeek(week:String):Null<AssetsModPack>
  {
    if (week == null || week.length == 0) return null;
    for (pack in packs())
    {
      if (pack.week == week) return pack;
    }
    return null;
  }

  /** 某个角色由哪个包提供（大小写不敏感，角色 id 在谱面里的大小写很不统一）。 */
  public static function ownerPack(characterId:String):Null<AssetsModPack>
  {
    if (characterId == null || characterId.length == 0) return null;

    var needle:String = characterId.toLowerCase();
    for (pack in packs())
    {
      for (name in pack.characters)
      {
        if (name != null && name.toLowerCase() == needle) return pack;
      }
    }
    return null;
  }

  /** 已启用的资源包一共提供多少个角色。 */
  public static function enabledCharacterCount():Int
  {
    var count:Int = 0;
    for (pack in packs())
    {
      if (pack.installed && pack.enabled) count += pack.characters.length;
    }
    return count;
  }

  /* ===================== 诊断 ===================== */

  /**
   * 角色取不到时，用一句「人话」说明它为什么不在。
   *
   * `CharacterDataParser.fetchCharacterData()` 找不到角色时原本只 trace 一句 not found，
   * 玩家看到的却是「角色变成默认的了」。这里把「属于哪个包、是没装还是没开」讲清楚。
   *
   * @return 一句可直接展示的中文说明，或 `null`（不是资源包的问题）。
   */
  public static function explainMissingCharacter(characterId:String):Null<String>
  {
    var pack:Null<AssetsModPack> = ownerPack(characterId);
    if (pack == null) return null;

    if (!pack.installed) return '角色 "$characterId" 由资源包 "${pack.name}" 提供，但 ${pack.dirName} 没有安装（应放在 mods/${pack.dirName}/）。';
    if (!pack.enabled) return '角色 "$characterId" 由资源包 "${pack.name}" 提供，但该资源包被关掉了，请在「模组」里启用 ${pack.dirName}。';

    // 包在、开着、也声明了这个角色，却还是读不到数据 —— 包本身缺文件。
    return '资源包 "${pack.name}" 声明了角色 "$characterId"，但包里没有 data/characters/$characterId.json。';
  }

  /**
   * 启动时检查一遍：索引里有、但没装或被关掉的包，集中报一次。
   *
   * 只在有缺失时提示（正常安装一个提示都没有），并且只发**一条** toast ——
   * 八个包各弹一次会把屏幕铺满。
   */
  public static function reportMissingPacks():Void
  {
    var missing:Array<AssetsModPack> = [];
    var disabled:Array<AssetsModPack> = [];

    for (pack in packs())
    {
      if (!pack.installed) missing.push(pack);
      else if (!pack.enabled) disabled.push(pack);
    }

    if (missing.length == 0 && disabled.length == 0) return;

    var lines:Array<String> = [];
    for (pack in missing)
    {
      trace(' WARNING '.warning() + '[AssetsMod] 资源包缺失：${pack.dirName}（${pack.name}），角色 ${pack.characters.join(', ')} 将不可用。');
      lines.push('未安装：${pack.dirName}');
    }
    for (pack in disabled)
    {
      trace('[AssetsMod] 资源包未启用：${pack.dirName}（${pack.name}）。');
      lines.push('未启用：${pack.dirName}');
    }

    var total:Int = missing.length + disabled.length;
    NotificationCenter.show('资源扩展包不完整', '有 $total 个按周拆分的角色包没有生效，相关角色会退回默认外观：\n' + lines.join('\n'),
      missing.length > 0 ? NotificationKind.WARNING : NotificationKind.INFO, 9.0);
  }

  /**
   * 检查一个包有没有装「不该装的东西」。
   *
   * `essential: false` 的包只允许 `data/characters` 与 `shared/images/characters`
   * （以及 `images/characters`）。出现 `data/ui`、`data/stages`、`fonts/` 之类就违反
   * 「必需资源留在内置资源里」的约定 —— 玩家关掉包时那些东西会一起消失。
   *
   * @return 违规的相对路径列表，空数组表示没有问题。
   */
  public static function validatePack(dirName:String):Array<String>
  {
    var result:Array<String> = [];
    #if sys
    var root:Null<String> = ModRegistry.modsRoot();
    if (root == null) return result;

    var modDir:String = haxe.io.Path.join([root, dirName]);
    if (!FileSystem.exists(modDir) || !FileSystem.isDirectory(modDir)) return result;

    var allowed:Array<String> = [
      MANIFEST_FILE,
      '_polymod_meta.json',
      '_polymod_icon.png',
      'README.md',
      'data',
      'shared',
      'images'
    ];

    for (name in FileSystem.readDirectory(modDir))
    {
      if (!allowed.contains(name)) result.push(name);
    }

    // `data/` 下只允许 `characters/`。
    result = result.concat(unexpectedChildren(modDir, 'data', ['characters']));
    // `shared/` 下只允许 `images/`，`shared/images/` 下只允许 `characters/`。
    result = result.concat(unexpectedChildren(modDir, 'shared', ['images']));
    result = result.concat(unexpectedChildren(modDir, 'shared/images', ['characters']));
    #end
    return result;
  }

  /**
   * 启动时对已安装的包跑一遍 {@link validatePack}，违规只记日志。
   *
   * 不弹 toast：这是给做包的人看的，玩家既看不懂也改不了。
   */
  public static function validateInstalledPacks():Void
  {
    for (pack in packs())
    {
      if (!pack.installed) continue;
      var violations:Array<String> = validatePack(pack.dirName);
      if (violations.length == 0) continue;
      trace(' WARNING '.warning() + '[AssetsMod] ${pack.dirName} 含非角色内容（${violations.join(', ')}）；'
        + 'UI / 舞台 / 字体等必需资源必须留在内置资源里。');
    }
  }

  /* ===================== 小工具 ===================== */

  static function packDirectory(dirName:String):Null<String>
  {
    #if sys
    var root:Null<String> = ModRegistry.modsRoot();
    if (root == null) return null;
    return haxe.io.Path.join([root, dirName]);
    #else
    return null;
    #end
  }

  static function readManifest(dirName:String):Null<Dynamic>
  {
    #if sys
    var path:Null<String> = ModRegistry.fileIn(dirName, MANIFEST_FILE);
    if (path == null) return null;

    try
    {
      var raw:Null<String> = sys.io.File.getContent(path);
      if (raw == null || StringTools.trim(raw).length == 0) return null;
      var parsed:Null<Dynamic> = funkin.modding.PsychJson.parse(raw);
      // `format` 不对就不是资源包（可能是别的引擎顺手放了个同名文件）。
      if (parsed == null) return null;
      var format:String = field(parsed, 'format', '');
      if (format.length > 0 && format.toLowerCase() != FORMAT_ID) return null;
      return parsed;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[AssetsMod] 无法解析 ${dirName}/${MANIFEST_FILE}：$e');
      return null;
    }
    #else
    return null;
    #end
  }

  static function unexpectedChildren(modDir:String, relative:String, allowed:Array<String>):Array<String>
  {
    var result:Array<String> = [];
    #if sys
    var dir:String = haxe.io.Path.join([modDir, relative]);
    if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return result;

    for (name in FileSystem.readDirectory(dir))
    {
      if (!allowed.contains(name)) result.push('$relative/$name');
    }
    #end
    return result;
  }

  static function field(raw:Null<Dynamic>, name:String, fallback:String):String
  {
    if (raw == null) return fallback;
    var value:Dynamic = Reflect.field(raw, name);
    if (value == null) return fallback;
    var text:String = Std.string(value);
    return (text == null || text == 'null') ? fallback : text;
  }

  static inline function mergedString(raw:Null<Dynamic>, name:String, fallback:String):String
  {
    return field(raw, name, fallback);
  }

  static function boolField(raw:Null<Dynamic>, name:String, fallback:Bool):Bool
  {
    if (raw == null) return fallback;
    var value:Dynamic = Reflect.field(raw, name);
    if (value == null) return fallback;
    if (Std.isOfType(value, Bool)) return value;
    return Std.string(value).toLowerCase() == 'true';
  }

  static function stringArray(raw:Null<Dynamic>, name:String):Array<String>
  {
    var result:Array<String> = [];
    if (raw == null) return result;

    var value:Dynamic = Reflect.field(raw, name);
    if (value == null || !Std.isOfType(value, Array)) return result;

    for (item in (value:Array<Dynamic>))
    {
      if (item == null) continue;
      var text:String = Std.string(item);
      if (text != null && text.length > 0 && text != 'null') result.push(text);
    }
    return result;
  }

  static function nonEmpty(value:Array<String>, fallback:Array<String>):Array<String>
  {
    return (value != null && value.length > 0) ? value : fallback;
  }
}
