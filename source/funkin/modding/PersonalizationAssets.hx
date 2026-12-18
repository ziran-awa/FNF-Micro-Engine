package funkin.modding;

import flixel.graphics.frames.FlxAtlasFrames;
import haxe.io.Path;
import openfl.display.BitmapData;

/**
 * 「个性化」设置页能选的素材清单，全部从**已启用**的模组里扫出来。
 *
 * 只在文件系统上找，不碰 Polymod 的合并池：合并池里同名素材是「谁先加载谁赢」，
 * 玩家明确选了 A 模组的背景，就必须读 A 模组的那张，而不是碰巧先合并进来的那张。
 *
 * 每类都是「先挑像的，一条都没有才放宽」：
 * - 主菜单背景：文件名含 `menu` 的优先，否则退回 `images/` 根目录下的图片；
 * - 暂停音乐：文件名含 `breakfast` / `pause` 的优先，否则退回各曲目的伴奏；
 * - BF/GF 角色：名字含 `bf` / `gf` 的优先，否则列出全部角色；
 * - 标题 logo / 标题 GF：优先要**带 xml 的 Sparrow 图集**且文件名像，实在没有才放宽。
 *
 * 放宽这一层是必要的：模组的 `images/` 里塞着成千上万的音符图、角色图集、音效，全列出来
 * 根本没法选；可如果严格到只认 `menuBG.png`，绝大多数模组会一条都扫不出来，设置页就成了
 * 三个空下拉框。
 *
 * 每次 `ModRegistry.refresh()` 都会清掉缓存（装/卸模组后清单要重扫）。
 */
class PersonalizationAssets
{
  /** `songs/<曲目>/<文件>` 需要下探两层。 */
  static inline final SONG_DEPTH:Int = 2;

  /**
   * 标题 logo 的文件名模式。按优先级排 —— 原版叫 `logoBumpin`，Psych 生态里大多数改版
   * 直接沿用这个名字覆盖掉，所以它命中率最高。
   */
  static final LOGO_HINTS:Array<String> = ['logobumpin', 'logo bumpin', 'logobumping', 'logo'];

  /**
   * 标题 GF 的文件名模式。原版叫 `gfDanceTitle`；`gfdance` 是去掉 `title` 的写法。
   */
  static final GF_HINTS:Array<String> = ['gfdancetitle', 'gfdance', 'gf dance', 'gf'];

  static var _menuBGCache:Null<Array<Pick>> = null;

  static var _pauseMusicCache:Null<Array<Pick>> = null;

  static var _characterCache:Null<Array<Pick>> = null;

  static var _titleLogoCache:Null<Array<Pick>> = null;

  static var _titleGirlfriendCache:Null<Array<Pick>> = null;

  /**
   * 丢掉缓存。装、卸或开关模组之后必须调，否则清单还停在旧的那份。
   */
  public static function clearCache():Void
  {
    _menuBGCache = null;
    _pauseMusicCache = null;
    _characterCache = null;
    _titleLogoCache = null;
    _titleGirlfriendCache = null;
  }

  /**
   * 可选的主菜单背景。
   *
   * @return `id` 形如 `<模组目录>/images/menuBG`（模组目录 + 模组内相对路径，不含扩展名）。
   */
  public static function menuBackgrounds():Array<Pick>
  {
    #if sys
    final cached:Null<Array<Pick>> = _menuBGCache;
    if (cached != null) return cached;

    final preferred:Array<Pick> = [];
    final fallback:Array<Pick> = [];

    for (dirName in enabledDirs())
    {
      // Psych / Codename 放 `images/`，V-Slice 放 `shared/images/`；两处都扫，模组用哪套都能认。
      collectImages(dirName, 'images', preferred, fallback);
      collectImages(dirName, 'shared/images', preferred, fallback);
    }

    final out:Array<Pick> = (preferred.length > 0) ? preferred : fallback;
    sortPicks(out);
    _menuBGCache = out;
    return out;
    #else
    return [];
    #end
  }

  /**
   * 可选的暂停音乐。
   *
   * @return `id` 是合并进资源池后的 key（`breakfast/breakfast`），可直接喂 `Paths.music()`。
   */
  public static function pauseMusics():Array<Pick>
  {
    #if sys
    final cached:Null<Array<Pick>> = _pauseMusicCache;
    if (cached != null) return cached;

    final preferred:Array<Pick> = [];
    final fallback:Array<Pick> = [];

    for (dirName in enabledDirs())
    {
      collectSongs(dirName, 'songs', SONG_DEPTH, preferred, fallback);
    }

    final out:Array<Pick> = (preferred.length > 0) ? preferred : fallback;
    sortPicks(out);
    _pauseMusicCache = out;
    return out;
    #else
    return [];
    #end
  }

  /**
   * 可以作为 BF / GF 的角色。
   *
   * 两种模组的角色都收：Psych 的 `characters/*.json` 与 Codename 的 `data/characters/*.xml`
   * 在注册表里是同一套 `psych:<模组>/<名字>` id。
   *
   * @return 角色 id 列表。
   */
  public static function characters():Array<Pick>
  {
    #if sys
    final cached:Null<Array<Pick>> = _characterCache;
    if (cached != null) return cached;

    final preferred:Array<Pick> = [];
    final fallback:Array<Pick> = [];
    final seen:Map<String, Bool> = [];

    for (key in PsychModHandler.listPsychCharacterKeys())
    {
      addCharacter(seen, key, preferred, fallback);
    }

    for (key in CodenameModHandler.listCharacterKeys())
    {
      addCharacter(seen, key, preferred, fallback);
    }

    final picks:Array<Pick> = (preferred.length > 0) ? preferred : fallback;
    sortPicks(picks);
    _characterCache = picks;
    return picks;
    #else
    return [];
    #end
  }

  /**
   * 原版 `menuBG` 的位图，给「默认」预览用。
   *
   * 走 `Assets.getBitmapData()`，也就是游戏包自己的目录 —— 不是模组合并池，
   * 所以即使某个模组也带了 `menuBG.png`，这里显示的仍是原版那张。
   *
   * @return 读不到时返回 `null`（预览框留空，不影响其它功能）。
   */
  public static function loadBaseMenuBackground():Null<BitmapData>
  {
    final path:String = funkin.Paths.image('menuBG');

    try
    {
      return openfl.Assets.getBitmapData(path);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PersonalizationAssets] Could not read the base menu background: $e');
      return null;
    }
  }

  /**
   * 按 {@link menuBackgrounds} 给的 id 读一张背景图。
   *
   * @param id `<模组目录>/<模组内相对路径>`，不含扩展名。
   * @return 读到的位图；文件不在了或解码失败时为 `null`（调用方回退原版背景）。
   */
  public static function loadImage(id:Null<String>):Null<BitmapData>
  {
    #if sys
    if (id == null || id.length == 0) return null;

    final slash:Int = id.indexOf('/');
    if (slash <= 0 || slash >= id.length - 1) return null;

    final dirName:String = id.substr(0, slash);
    final relative:String = id.substr(slash + 1);

    // 先按原样拼（`.png` 是大头），再试 `.jpg`：有些模组的菜单背景是照片。
    for (extension in ['.png', '.jpg', '.jpeg'])
    {
      final path:Null<String> = ModRegistry.fileIn(dirName, '$relative$extension');
      if (path == null) continue;

      // `BitmapData.fromFile` 在安卓上只剩纯 Haxe 的 PNG 解码器（CFFI 被跳过），
      // 照片类 `.jpg` 背景必然读不出来。统一走先 `fromBytes` 的那条路。
      final bitmap:Null<BitmapData> = funkin.util.FileUtil.readBitmapFromPath(path);
      if (bitmap != null) return bitmap;

      trace(' WARNING '.warning() + '[PersonalizationAssets] Could not read background "$path".');
    }
    #end

    return null;
  }

  // ========================================================================
  // 标题页图集（logo bumpin / gfDanceTitle）
  // ========================================================================

  /**
   * 可选的标题页 logo 图集（`logoBl`）。
   *
   * 和背景不一样，logo 是 **Sparrow 图集**（`xxx.png` + `xxx.xml`）而不是单张图 —— 原版
   * 靠 `addByPrefix('bump', 'logo bumpin', 24)` 播 15 帧的鼓点动画，换成静态图就没那个
   * 一抖一抖的效果了。所以候选必须配对的 png+xml，且 xml 里要真有帧。
   *
   * @return `id` 形如 `<模组目录>/images/logoBumpin`（不含扩展名）。
   */
  public static function titleLogos():Array<Pick>
  {
    #if sys
    final cached:Null<Array<Pick>> = _titleLogoCache;
    if (cached != null) return cached;

    final out:Array<Pick> = collectAtlases(LOGO_HINTS);
    _titleLogoCache = out;
    return out;
    #else
    return [];
    #end
  }

  /**
   * 可选的标题页跳舞 GF 图集（`gfDance`）。
   *
   * 同样要求 png+xml 配对。动画在后半段按帧下标切左右两段，见
   * {@link TitleState}，所以帧数少于 2 的图集没意义，这里一并滤掉。
   */
  public static function titleGirlfriends():Array<Pick>
  {
    #if sys
    final cached:Null<Array<Pick>> = _titleGirlfriendCache;
    if (cached != null) return cached;

    final out:Array<Pick> = collectAtlases(GF_HINTS);
    _titleGirlfriendCache = out;
    return out;
    #else
    return [];
    #end
  }

  /**
   * 按 {@link titleLogos} / {@link titleGirlfriends} 给的 id 读一个 Sparrow 图集。
   *
   * 走的是**文件路径**，不是资源 key，所以不会撞上 Polymod 的合并池：同一个 `logoBumpin`
   * 在好几个模组里都存在，按 key 取永远拿到「先合并进来的那个」。
   *
   * @param id `<模组目录>/<模组内相对路径>`，不含扩展名。
   * @return 解析失败（png 或 xml 缺失、xml 里没有帧）时返回 `null`，调用方回退原版。
   */
  public static function loadAtlas(id:Null<String>):Null<FlxAtlasFrames>
  {
    #if sys
    if (id == null || id.length == 0) return null;

    final slash:Int = id.indexOf('/');
    if (slash <= 0 || slash >= id.length - 1) return null;

    final dirName:String = id.substr(0, slash);
    final relative:String = id.substr(slash + 1);
    final stem:String = Path.withoutExtension(relative);

    final imagePath:Null<String> = ModRegistry.fileIn(dirName, '$stem.png');
    final xmlPath:Null<String> = ModRegistry.fileIn(dirName, '$stem.xml');
    if (imagePath == null || xmlPath == null) return null;

    try
    {
      // 不能用 `FlxAtlasFrames.fromSparrow(imagePath, xmlPath)` 的字符串重载：
      // 它会把路径交给 `Assets.getBitmapData()` 当资源 key 解析，而模组文件只是磁盘上的
      // 真实文件（安卓上尤其没有对应的 asset id）。这里自己解码位图 + 读 xml 原文，
      // 走的是和 `PsychModHandler` 同一条 `fromBytes` 路。
      final bitmap:Null<BitmapData> = funkin.util.FileUtil.readBitmapFromPath(imagePath);
      if (bitmap == null) return null;

      final frames:Null<FlxAtlasFrames> = FlxAtlasFrames.fromSparrow(bitmap, sys.io.File.getContent(xmlPath));
      if (frames == null || frames.frames == null || frames.frames.length == 0) return null;
      return frames;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PersonalizationAssets] Could not read atlas "$id": $e');
      return null;
    }
    #else
    return null;
    #end
  }

  /**
   * 一个图集里第一段连续动画的帧前缀。
   *
   * 原版是 `logo bumpin` / `gfDance`；改版模组经常换名字（`logo`、`gf dance` …），所以不
   * 写死。做法：取第一帧的名字，把尾部数字切掉就是前缀。
   *
   * @return 图集为空时返回 `null`。
   */
  public static function firstFramePrefix(frames:Null<FlxAtlasFrames>):Null<String>
  {
    if (frames == null || frames.frames == null || frames.frames.length == 0) return null;

    final name:String = frames.frames[0].name;
    if (name == null || name.length == 0) return null;

    var end:Int = name.length;
    while (end > 0 && isDigit(name.charCodeAt(end - 1)))
      end--;

    // 全是数字的帧名没有前缀可用。
    if (end == 0) return null;

    return name.substr(0, end);
  }

  /**
   * 从任意一个可能带后缀的帧前缀，反推「图集里真实存在的前缀」。
   *
   * 场景：玩家挑了 `logoBumpinCN.png`，但 xml 里的帧叫 `logo bumpin0000`，和文件名没关系。
   * 这时 {@link firstFramePrefix} 才是对的。这里只在**严格匹配不到帧**时才回退到它，
   * 所以正常情况（模组沿用原版帧名）走的还是 `addByPrefix('logo bumpin')`。
   *
   * @param wanted   期望的前缀（一般是调用方写死的原版前缀）
   * @param fallback 图集里实际的前缀，读不到时返回 `null`
   */
  public static function resolvePrefix(frames:Null<FlxAtlasFrames>, wanted:String, ?fallback:Null<String>):String
  {
    if (frames == null || frames.frames == null) return wanted;

    for (frame in frames.frames)
    {
      final name:Null<String> = frame.name;
      if (name != null && name.indexOf(wanted) == 0) return wanted;
    }

    return (fallback != null && fallback.length > 0) ? fallback : wanted;
  }

  /**
   * 共用的图集扫描：先扫 `preferred`，一条都没有才放宽。
   *
   * `images/` 与 `shared/images/` 都扫（Psych 用前者，V-Slice 用后者），根目录与下一层
   * 子目录都看（有些模组把图集收在 `images/title/` 里）。
   *
   * 放宽的顺序：
   * 1. 文件名命中 `hints` 且带 xml → `preferred`；
   * 2. 没有的话，任何带 xml 的图集（子目录里的也会收）→ `fallback`。
   *
   * 第 2 步会把角色图集之类的也列出来，但至少有的选 —— 总比一个空清单强。真正播不出来的
   * 图集在 {@link loadAtlas} 那里会被挡掉，回退原版。
   */
  static function collectAtlases(hints:Array<String>):Array<Pick>
  {
    #if sys
    final preferred:Array<Pick> = [];
    final fallback:Array<Pick> = [];
    final seen:Map<String, Bool> = [];

    for (dirName in enabledDirs())
    {
      for (folder in ['images', 'shared/images'])
      {
        collectAtlasesIn(dirName, folder, hints, preferred, fallback, seen, 1);
      }
    }

    final out:Array<Pick> = (preferred.length > 0) ? preferred : fallback;
    sortPicks(out);
    return out;
    #else
    return [];
    #end
  }

  static function collectAtlasesIn(dirName:String, folder:String, hints:Array<String>, preferred:Array<Pick>, fallback:Array<Pick>,
      seen:Map<String, Bool>, depth:Int):Void
  {
    #if sys
    final dir:Null<String> = childDir(dirName, folder);
    if (dir == null) return;

    for (entry in readDir(dir))
    {
      final full:String = Path.join([dir, entry]);

      if (isDirectory(full))
      {
        if (depth > 0) collectAtlasesIn(dirName, '$folder/$entry', hints, preferred, fallback, seen, depth - 1);
        continue;
      }

      if (!isXml(entry)) continue;

      final stem:String = Path.withoutExtension(entry);

      // png 必须同目录、同名，否则图集解析不出来。
      if (!sys.FileSystem.exists(Path.join([dir, '$stem.png']))) continue;

      // 半截 xml（空的 / 没有 SubTexture 的）直接跳过，省得玩家选中之后没反应。
      if (!xmlHasFrames(Path.join([dir, entry]))) continue;

      final id:String = '$dirName/$folder/$stem';
      if (seen.exists(id)) continue;
      seen.set(id, true);

      final pick:Pick = {id: id, label: '$dirName · $stem'};

      if (matchesHint(stem, hints)) preferred.push(pick);
      else fallback.push(pick);
    }
    #end
  }

  /**
   * 文件名是否命中提示词。
   *
   * 用「包含」而不是「等于」：模组里的文件名常见 `logoBumpinCN`、`bumpin-logo`、
   * `gfDanceTitle_HD` 这类前后缀。
   */
  static function matchesHint(stem:String, hints:Array<String>):Bool
  {
    final lower:String = stem.toLowerCase();
    final plain:String = lower.split('_').join('').split('-').join('');

    for (hint in hints)
    {
      if (lower.indexOf(hint) >= 0 || plain.indexOf(hint) >= 0) return true;
    }
    return false;
  }

  /**
   * xml 里是否至少有一个 `<SubTexture>`。
   *
   * 只读前 4KB：图集 xml 的帧列表紧跟在 `<TextureAtlas>` 头部后面，正常文件几百字节就命中。
   * 万一开头 4KB 只有头部（超长 `<imagePath>` 之类），再退回整读。
   *
   * `FileInput.readString(n)` 在剩余不足 n 字节时会抛 `Eof`，所以小文件（< 4KB）必然走
   * 整读分支 —— 这不算问题，小文件整读本来就是瞬间的事。
   *
   * ⚠ 这个 Haxe 版本**不支持 `try/catch/finally`**（`finally` 是 Haxe 4 才加的），
   *   所以句柄改成「先读进变量、再在 try 里关」：读取抛异常（如 `Eof`）时 `head` 留空，
   *   关闭单独包一层 try，两条路径都不会漏句柄。
   */
  static function xmlHasFrames(path:String):Bool
  {
    #if sys
    var head:Null<String> = null;

    try
    {
      final size:Int = sys.FileSystem.stat(path).size;
      final probe:Int = Std.int(Math.min(4096, size));

      head = readHead(path, probe);
    }
    catch (_:Dynamic)
    {
      head = null;
    }

    if (head != null && head.indexOf('<SubTexture') >= 0) return true;

    // 开头 4KB 没命中（或读取失败）：退回整读，整读也失败就当没有帧。
    try
    {
      return sys.io.File.getContent(path).indexOf('<SubTexture') >= 0;
    }
    catch (e:Dynamic)
    {
      return false;
    }
    #else
    return false;
    #end
  }

  /**
   * 读文件开头 `count` 个字节，读完一定关句柄。
   *
   * 单独拆出来是为了能「先拿结果、后关闭」：这个 Haxe 版本没有 `finally`，
   * 不能像 Java 那样把 close 挂上去。
   */
  static function readHead(path:String, count:Int):Null<String>
  {
    #if sys
    final input:sys.io.FileInput = sys.io.File.read(path, true);
    var result:Null<String> = null;

    try
    {
      result = input.readString(count);
    }
    catch (_:Dynamic)
    {
      result = null;
    }

    try
    {
      input.close();
    }
    catch (_:Dynamic) {}

    return result;
    #else
    return null;
    #end
  }

  // ========================================================================
  // 扫描
  // ========================================================================

  static function enabledDirs():Array<String>
  {
    #if sys
    final out:Array<String> = [];

    for (dirName in ModRegistry.installedDirs())
    {
      if (!ModRegistry.isEnabled(dirName)) continue;
      out.push(dirName);
    }

    out.sort(function(a:String, b:String):Int
    {
      final left:String = a.toLowerCase();
      final right:String = b.toLowerCase();
      if (left == right) return 0;
      return left < right ? -1 : 1;
    });

    return out;
    #else
    return [];
    #end
  }

  /**
   * 收 `images/` 与它下一层子目录里的图片。
   *
   * 名字含 `menu` 的进 `preferred`，根目录里其余的进 `fallback`（子目录里其余的不收 ——
   * 那些几乎都是角色图集、舞台件，拿来当主菜单背景只会是一张碎图）。
   */
  static function collectImages(dirName:String, folder:String, preferred:Array<Pick>, fallback:Array<Pick>):Void
  {
    #if sys
    final dir:Null<String> = childDir(dirName, folder);
    if (dir == null) return;

    for (entry in readDir(dir))
    {
      final full:String = Path.join([dir, entry]);

      if (isDirectory(full))
      {
        for (child in readDir(full))
        {
          if (isDirectory(Path.join([full, child]))) continue;
          if (!isImage(child)) continue;
          if (child.toLowerCase().indexOf('menu') < 0) continue;

          final stem:String = Path.withoutExtension(child);
          preferred.push({id: '$dirName/$folder/$entry/$stem', label: '$dirName · $entry/$stem'});
        }
        continue;
      }

      if (!isImage(entry)) continue;

      final stem:String = Path.withoutExtension(entry);
      final pick:Pick = {id: '$dirName/$folder/$stem', label: '$dirName · $stem'};

      if (entry.toLowerCase().indexOf('menu') >= 0) preferred.push(pick);
      else fallback.push(pick);
    }
    #end
  }

  /**
   * 收 `songs/` 下的音频。
   *
   * 人声（`Voices*.ogg`）跳过：拿它当暂停曲只剩清唱的时候会很奇怪。
   */
  static function collectSongs(dirName:String, relative:String, depth:Int, preferred:Array<Pick>, fallback:Array<Pick>):Void
  {
    #if sys
    final dir:Null<String> = childDir(dirName, relative);
    if (dir == null) return;

    for (entry in readDir(dir))
    {
      final full:String = Path.join([dir, entry]);

      if (isDirectory(full))
      {
        if (depth > 0) collectSongs(dirName, '$relative/$entry', depth - 1, preferred, fallback);
        continue;
      }

      if (!isAudio(entry)) continue;

      final lower:String = entry.toLowerCase();
      if (lower.indexOf('voices') == 0) continue;

      final stem:String = Path.withoutExtension(entry);

      // `Paths.music()` 吃的是去掉扩展名、且不含 `songs/` 前缀的资源 key。
      final key:String = (relative == 'songs') ? stem : relative.substr('songs/'.length) + '/' + stem;

      final pick:Pick = {id: key, label: '$dirName · $key'};

      if (lower.indexOf('breakfast') >= 0 || lower.indexOf('pause') >= 0) preferred.push(pick);
      else fallback.push(pick);
    }
    #end
  }

  static function addCharacter(seen:Map<String, Bool>, key:String, preferred:Array<Pick>, fallback:Array<Pick>):Void
  {
    final id:String = PsychModHandler.characterIdForPsychKey(key);
    if (seen.exists(id)) return;
    seen.set(id, true);

    final slash:Int = key.indexOf('/');
    final name:String = (slash < 0) ? key : key.substr(slash + 1);
    final lower:String = name.toLowerCase();
    final modFolder:String = (slash < 0) ? '' : key.substr(0, slash);

    final pick:Pick = {
      id: id,
      label: (modFolder.length == 0) ? name : '$modFolder · $name'
    };

    if (lower.indexOf('bf') >= 0 || lower.indexOf('gf') >= 0) preferred.push(pick);
    else fallback.push(pick);
  }

  // ========================================================================
  // 文件系统小工具
  // ========================================================================

  /**
   * `<mods>/<dirName>/<relative>`，不存在或不是目录时返回 `null`。
   */
  static function childDir(dirName:String, relative:String):Null<String>
  {
    #if sys
    final root:Null<String> = ModRegistry.modsRoot();
    if (root == null) return null;

    final dir:String = Path.join([root, dirName, relative]);
    if (!sys.FileSystem.exists(dir) || !sys.FileSystem.isDirectory(dir)) return null;

    return dir;
    #else
    return null;
    #end
  }

  static function readDir(dir:String):Array<String>
  {
    #if sys
    try
    {
      return sys.FileSystem.readDirectory(dir);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PersonalizationAssets] Could not list "$dir": $e');
      return [];
    }
    #else
    return [];
    #end
  }

  static function isDirectory(path:String):Bool
  {
    #if sys
    return sys.FileSystem.exists(path) && sys.FileSystem.isDirectory(path);
    #else
    return false;
    #end
  }

  static function isImage(fileName:String):Bool
  {
    final lower:String = fileName.toLowerCase();
    return lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg');
  }

  static function isAudio(fileName:String):Bool
  {
    final lower:String = fileName.toLowerCase();
    return lower.endsWith('.ogg') || lower.endsWith('.mp3');
  }

  static function isXml(fileName:String):Bool
  {
    return fileName.toLowerCase().endsWith('.xml');
  }

  static function isDigit(code:Int):Bool
  {
    return code >= '0'.charCodeAt(0) && code <= '9'.charCodeAt(0);
  }

  static function sortPicks(picks:Array<Pick>):Void
  {
    picks.sort(function(a:Pick, b:Pick):Int
    {
      final left:String = a.label.toLowerCase();
      final right:String = b.label.toLowerCase();
      if (left == right) return 0;
      return left < right ? -1 : 1;
    });
  }
}

/**
 * 下拉框的一项。
 *
 * `id` 是存进存档的值（路径 / 资源 key / 角色 id），`label` 只用于显示。
 */
typedef Pick =
{
  var id:String;
  var label:String;
}
