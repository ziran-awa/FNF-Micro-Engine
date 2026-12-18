package funkin;

import flixel.graphics.frames.FlxAtlasFrames;
import animate.FlxAnimateFrames;
import funkin.graphics.FunkinSprite.AtlasSpriteSettings;
import funkin.modding.PsychModHandler;
import openfl.utils.AssetType;
import funkin.util.macro.ConsoleMacro;
import haxe.io.Path;
import openfl.media.Sound;
import sys.io.File;
import sys.FileSystem;

/**
 * A core class which handles determining asset paths.
 */
@:nullSafety
class Paths implements ConsoleClass
{
  static var currentLevel:Null<String> = null;
  static final psychSongAudioCache:Map<String, Sound> = [];

  public static function setCurrentLevel(name:Null<String>):Void
  {
    if (name == null)
    {
      currentLevel = null;
    }
    else
    {
      currentLevel = name.toLowerCase();
    }
  }

  public static function stripLibrary(path:String):String
  {
    var parts:Array<String> = path.split(':');
    if (parts.length < 2) return path;
    return parts[1];
  }

  public static function getLibrary(path:String):String
  {
    var parts:Array<String> = path.split(':');
    if (parts.length < 2) return 'preload';
    return parts[0];
  }

  static function getPath(file:String, type:AssetType, library:Null<String>):String
  {
    if (library != null) return getLibraryPath(file, library);

    // A song's mod owns its files even when a same-named asset exists in shared/currentLevel.
    // Resolve that mod before the game libraries so a base asset cannot shadow the mod's copy.
    var psychPath:Null<String> = getPsychModPath(file);
    if (psychPath != null && Assets.exists(psychPath, type)) return psychPath;

    if (currentLevel != null)
    {
      var levelPath:String = getLibraryPathForce(file, currentLevel);
      if (Assets.exists(levelPath, type)) return levelPath;
      // 基础内容包只能把整周素材暴露成合并池 id（理由见 `getLibraryPath`）。
      var mergedLevel:String = 'assets/$currentLevel/$file';
      if (Assets.exists(mergedLevel, type)) return mergedLevel;
    }

    var levelPath:String = getLibraryPathForce(file, 'shared');
    if (Assets.exists(levelPath, type)) return levelPath;

    var mergedShared:String = 'assets/shared/$file';
    if (Assets.exists(mergedShared, type)) return mergedShared;

    return getPreloadPath(file);
  }

  /**
   * Look for a file in the current Psych Engine mod, which stores assets at its root.
   *
   * @param file The path relative to the library root, for example `images/characters/bf.png`.
   * @return The asset path to load, or `null` when no Psych mod ships the file.
   */
  static function getPsychModPath(file:String):Null<String>
  {
    #if sys
    var root:Null<String> = PsychModHandler.modsRoot();
    if (root == null) return null;

    var currentMod:String = funkin.modding.psych.PsychMods.currentMod();
    // Psych 与 MicroMod 都按「资产在 mod 根」的布局存（`images/` 而不是 `shared/images/`），
    // 只用 isPsychMod 会把 MicroMod 的图漏掉 —— 表现就是「资源包里的文件明明在，游戏说找不到」。
    if (currentMod.length == 0 || !PsychModHandler.hasRootAssetLayout(currentMod)) return null;

    var candidate:String = '';
    try
    {
      candidate = haxe.io.Path.join([root, currentMod, file]);
    }
    catch (e:Dynamic)
    {
      return null;
    }

    if (sys.FileSystem.exists(candidate) && !sys.FileSystem.isDirectory(candidate))
    {
      // Hand back a path in the form Polymod resolves: `assets/<file>` within the mod root.
      return 'assets/$file';
    }

    // 大小写不匹配：Psych 模组大量存在「JSON 写 `guardiands`、磁盘是 `GuardianDs.png`」的情况。
    // Windows 上文件系统不敏感，但 **Polymod 的资产池是按字符串精确索引的**，所以
    // `Assets.exists('assets/images/characters/…/guardiands.png')` 会返回 false，
    // 表现为「文件明明在，角色/图标却加载不出来」。这里按磁盘真实大小写再找一次。
    var fixed:Null<String> = correctModCase(root, currentMod, file);
    if (fixed != null) return 'assets/$fixed';
    #end

    return null;
  }

  /**
   * 在某个 mod 目录里按**大小写不敏感**的方式找出文件，返回磁盘上的真实相对路径。
   *
   * @param root `mods/` 根目录。
   * @param modDir mod 目录名。
   * @param file 期望的相对路径（可能大小写写错）。
   * @return 真实相对路径，找不到返回 `null`。
   */
  static function correctModCase(root:String, modDir:String, file:String):Null<String>
  {
    #if sys
    var segments:Array<String> = file.split('/');
    var current:String = haxe.io.Path.join([root, modDir]);
    var resolved:Array<String> = [];

    for (segment in segments)
    {
      if (segment == null || segment.length == 0) continue;

      var exact:String = haxe.io.Path.join([current, segment]);
      if (sys.FileSystem.exists(exact))
      {
        resolved.push(segment);
        current = exact;
        continue;
      }

      // 逐段列出目录做不敏感比较。段数很少（images/characters/xxx/f.png），代价可以接受。
      var names:Array<String> = [];
      try
      {
        names = sys.FileSystem.readDirectory(current);
      }
      catch (e:Dynamic)
      {
        return null;
      }

      var match:Null<String> = null;
      for (name in names)
      {
        if (name.toLowerCase() == segment.toLowerCase())
        {
          match = name;
          break;
        }
      }

      if (match == null) return null;

      resolved.push(match);
      current = haxe.io.Path.join([current, match]);
    }

    return resolved.length == 0 ? null : resolved.join('/');
    #else
    return null;
    #end
  }

  /**
   * Resolve a character's menu icon, supporting both mod layouts.
   *
   * V-Slice ships icons as `freeplay/icons/<name>pixel.png` (+ `.xml` for the animated ones),
   * while Psych Engine mods use `images/icons/icon-<name>.png`. Without the second form a Psych
   * character's icon is simply missing from Freeplay and the character select screen.
   *
   * @param iconId The icon name, as written in the character's data (`healthicon`).
   * @return The asset path of the icon image, or `null` when neither layout has it.
   */
  public static function resolveCharacterIcon(iconId:String):Null<String>
  {
    if (iconId == null || iconId.length == 0) return null;

    // V-Slice first, walking the name's dash separated parts like the base game does.
    final parts:Array<String> = iconId.split("-");
    var accumulated:String = '';
    var lastVSlice:String = '';

    for (i in 0...parts.length)
    {
      accumulated += parts[i];
      var candidate:String = 'freeplay/icons/${accumulated}pixel';
      if (hasBaseIconKey(candidate)) lastVSlice = candidate;
      if (i < parts.length - 1) accumulated += '-';
    }

    if (lastVSlice.length > 0) return lastVSlice;

    // Psych Engine layout.
    var psychCandidate:String = 'icons/icon-$iconId';
    if (hasBaseIconKey(psychCandidate)) return psychCandidate;

    // 老构建（还没打 `vanillaicons` 库时）才退回合并池。
    for (library in ['preload', 'shared'])
    {
      var vsCandidate:String = 'freeplay/icons/${parts[0]}pixel';
      if (Assets.exists(image(vsCandidate, library))) return '$library:$vsCandidate';
      if (Assets.exists(image('icons/icon-$iconId', library))) return '$library:icons/icon-$iconId';
    }

    // 最后一步：直接在所有已启用的模组目录里按文件名找一遍（大小写不敏感）。
    //
    // 上面的 `Assets.exists` 走的是 Polymod 合并池，而合并池**按字符串精确索引**：模组 JSON 写
    // `healthicon: "Sandy"`、磁盘是 `icon-sandy.png` 时，池里查不到，图标就"文件还在却丢了"。
    #if sys
    var root:Null<String> = PsychModHandler.modsRoot();
    if (root != null)
    {
      var dirs:Array<String> = funkin.modding.psych.PsychMods.enabledDirs();
      for (dir in funkin.modding.ModRegistry.microModDirs())
      {
        if (!dirs.contains(dir)) dirs.push(dir);
      }

      for (dir in dirs)
      {
        for (candidate in ['images/icons/icon-$iconId.png', 'images/icons/$iconId.png', 'images/freeplay/icons/${parts[0]}pixel.png'])
        {
          var fixed:Null<String> = correctModCase(root, dir, candidate);
          if (fixed != null) return 'assets/$fixed';
        }
      }
    }
    #end

    return null;
  }

  /**
   * 原版图标的独立资产库名。
   *
   * `default`（= 旧的 `preload`）是 Polymod 的**合并池**：mod 里的 `images/icons/icon-bf.png`
   * 会映射成和原版一模一样的 id，所以从那个库里查「原版 bf 的图标」拿到的是**某个 mod 的**。
   * `vanillaicons` 是单独打包的一份（见 `project.hxp`），显式库前缀不会被 Polymod 重定向。
   */
  public static inline final VANILLA_ICON_LIBRARY:String = 'vanillaicons';

  /**
   * `icons/icon-bf` / `freeplay/icons/bfpixel` 这类 key（不含 `images/` 前缀）在 `vanillaicons`
   * 独立库里是否存在。
   *
   * 公开版给调用方用：它们从别处拿到的是**裸 key**（`Paths.resolveCharacterIcon` 的返回值），
   * 不带库前缀就会落到合并池里被模组同名图顶掉。
   */
  public static function hasBaseIconKey(key:String):Bool
  {
    return Assets.exists(image(key, VANILLA_ICON_LIBRARY));
  }

  /**
   * 这个**图标名**（角色的 `healthIcon.id`，如 `bf` / `parents-christmas`）是不是游戏包自带的。
   *
   * 这是「原版角色」和「模组角色」的分界线：命中就说明游戏本体自己就有这张脸，
   * 那么无论当前歌曲属于哪个模组，都必须用它 —— 模组里同名的 `icon-bf.png` 是**覆盖**，
   * 而覆盖会让原版角色在模组歌里变成另一个人的脸，那不是我们要的效果。
   *
   * 只查 `vanillaicons` 独立库（见 {@link VANILLA_ICON_LIBRARY}），碰不到 Polymod 的合并池。
   */
  public static function hasBaseCharacterIcon(iconId:Null<String>):Bool
  {
    if (iconId == null || iconId.length == 0) return false;

    // 1. 独立库（`vanillaicons`）—— 正常构建都走这条，Polymod 的 mod 合并池碰不到它。
    if (hasBaseIconKey('icons/icon-$iconId')) return true;

    // V-Slice 的像素图标按 `-` 逐段累加：`parents-christmas` → `parentspixel` / `parents-christmaspixel`。
    final parts:Array<String> = iconId.split('-');
    var accumulated:String = '';
    for (i in 0...parts.length)
    {
      accumulated += parts[i];
      if (hasBaseIconKey('freeplay/icons/${accumulated}pixel')) return true;
      if (i < parts.length - 1) accumulated += '-';
    }

    // 2. 磁盘兜底。`Assets.exists("lib:...")` 依赖那个库的 manifest 已被 `Assets` 注册好，
    //    查不到时不能就此断定「原版没有这张脸」—— 打包后的 `assets/` 就摆在 exe 旁边，
    //    直接看文件最实在（桌面上这条几乎总能命中）。
    #if sys
    final gameDir:Null<String> = try funkin.util.FileUtil.gameDirectory catch (e:Dynamic) null;
    if (gameDir != null)
    {
      for (relative in baseIconDiskCandidates(iconId))
      {
        if (sys.FileSystem.exists(Path.join([gameDir, relative]))) return true;
      }
    }
    #end

    return false;
  }

  /**
   * 原版图标在磁盘上的候选相对路径（相对游戏根目录）。
   *
   * 打包后是 `assets/images/...`，开发目录里是 `assets/preload/images/...`；
   * `assets/vanillaicons/` 是 `project.hxp` 单独拷的那份，只当兜底。
   */
  static function baseIconDiskCandidates(iconId:String):Array<String>
  {
    final result:Array<String> = [];

    for (root in ['assets/vanillaicons/images', 'assets/images', 'assets/preload/images', 'assets/shared/images'])
    {
      result.push('$root/icons/icon-$iconId.png');
    }

    final parts:Array<String> = iconId.split('-');
    var accumulated:String = '';
    for (i in 0...parts.length)
    {
      accumulated += parts[i];
      for (root in ['assets/vanillaicons/images', 'assets/images', 'assets/preload/images', 'assets/shared/images'])
      {
        result.push('$root/freeplay/icons/${accumulated}pixel.png');
      }
      if (i < parts.length - 1) accumulated += '-';
    }

    return result;
  }

  /**
   * Resolve a character icon only from the game's shipped asset libraries.
   *
   * This is used when a mod-owned icon is missing; searching the active or another mod here
   * could return an unrelated icon with the same name.
   */
  public static function resolveBaseCharacterIcon(iconId:String):Null<String>
  {
    if (iconId == null || iconId.length == 0) return null;

    // 1. 独立库优先 —— 只有游戏包自带的那批图标，Polymod 的 mod 合并池碰不到它。
    var psychCandidate:String = 'icons/icon-$iconId';
    if (hasBaseIconKey(psychCandidate)) return '$VANILLA_ICON_LIBRARY:$psychCandidate';

    final parts:Array<String> = iconId.split('-');
    var accumulated:String = '';
    for (i in 0...parts.length)
    {
      accumulated += parts[i];
      var candidate:String = 'freeplay/icons/${accumulated}pixel';
      if (hasBaseIconKey(candidate)) return '$VANILLA_ICON_LIBRARY:$candidate';
      if (i < parts.length - 1) accumulated += '-';
    }

    // 2. 到此为止。**不要退回 `preload`/`shared`** —— 那两处的 `preload` 就是 Polymod 的合并池
    //    （见 {@link VANILLA_ICON_LIBRARY}），mod 里同名的 `icon-bf.png` 会赢，这正是
    //    「原版 bf 显示成别的模组的 bf」的直接来源。返回 null 后，桌面调用方会改走磁盘直读
    //    （`PsychModHandler.loadBaseIcon*`，那条路不经过资源索引），安卓则明确「没有原版图标」。
    return null;
  }

  public static function getLibraryPath(file:String, library = 'preload'):String
  {
    if (library == 'preload' || library == 'default') return getPreloadPath(file);

    // An explicit library is a request for that exact base-game library. Do not let a mod file
    // with the same name redirect it; callers use this for stable vanilla fallbacks.
    var forced:String = getLibraryPathForce(file, library);
    if (!Assets.exists(forced))
    {
      // 基础内容包里的整周素材（`week7:` 之类）注册不成真正的独立库 —— 那些库是
      // `project.hxp` 在**构建期**用 `addAssetLibrary` 建的，Polymod 只能在运行期把包里的
      // 文件暴露成合并池里的 `assets/<lib>/...`。所以真实库查不到时退回合并池：
      // 包内 `week7/images/x.png` ⇔ 资源 id `assets/week7/images/x.png`。
      var merged:String = 'assets/$library/$file';
      if (Assets.exists(merged)) return merged;
    }
    return forced;
  }

  static inline function getLibraryPathForce(file:String, library:String):String
  {
    return '$library:assets/$library/$file';
  }

  static inline function getPreloadPath(file:String):String
  {
    return 'assets/$file';
  }

  public static function file(file:String, type:AssetType = TEXT, ?library:String):String
  {
    return getPath(file, type, library);
  }

  public static function animateAtlas(path:String, ?library:String):String
  {
    return getLibraryPath('images/$path', library);
  }

  public static function txt(key:String, ?library:String):String
  {
    return getPath('data/$key.txt', TEXT, library);
  }

  public static function frag(key:String, ?library:String):String
  {
    return getPath('shaders/$key.frag', TEXT, library);
  }

  public static function vert(key:String, ?library:String):String
  {
    return getPath('shaders/$key.vert', TEXT, library);
  }

  public static function xml(key:String, ?library:String):String
  {
    return getPath('data/$key.xml', TEXT, library);
  }

  public static function json(key:String, ?library:String):String
  {
    return getPath('data/$key.json', TEXT, library);
  }

  public static function srt(key:String, ?library:String, ?directory:String = "data/"):String
  {
    return getPath('$directory$key.srt', TEXT, library);
  }

  public static function sound(key:String, ?library:String):String
  {
    return getPath('sounds/$key.${Constants.EXT_SOUND}', SOUND, library);
  }

  public static function soundRandom(key:String, min:Int, max:Int, ?library:String):String
  {
    return sound(key + FlxG.random.int(min, max), library);
  }

  public static function music(key:String, ?library:String):String
  {
    return getPath('music/$key.${Constants.EXT_SOUND}', MUSIC, library);
  }

  public static function videos(key:String, ?library:String):String
  {
    final path:Path = new Path(key);

    if (path.ext != null)
    {
      return getPath('videos/${path.file}.${path.ext}', BINARY, library ?? 'videos');
    }

    return getPath('videos/$key.${Constants.EXT_VIDEO}', BINARY, library ?? 'videos');
  }

  public static function voices(song:String, ?suffix:String = ''):String
  {
    if (suffix == null) suffix = ''; // no suffix, for a sorta backwards compatibility with older-ish voice files

    return songAudioId('${song.toLowerCase()}/Voices$suffix.${Constants.EXT_SOUND}');
  }

  /**
   * 歌曲音频的资源 id。
   *
   * `songs` 是构建期注册的独立库（`project.hxp` 的 `addAssetLibrary("songs")`），基础内容包
   * 提供不了它 —— Polymod 只能把包里的 `songs/<id>/Inst.ogg` 暴露成合并池 id
   * `assets/songs/<id>/Inst.ogg`。所以这里先看真库在不在，不在就退回合并池。
   *
   * 桌面端其实还有更靠前的磁盘直读（`psychSongAudioPath` → `Sound.fromFile`），
   * 这条兜底主要是给 `Assets.getSound()` 走索引的那条路与移动端用的。
   */
  static function songAudioId(file:String):String
  {
    var libraryPath:String = 'songs:assets/songs/$file';
    if (openfl.utils.Assets.exists(libraryPath)) return libraryPath;

    var mergedPath:String = 'assets/songs/$file';
    if (openfl.utils.Assets.exists(mergedPath)) return mergedPath;

    return libraryPath;
  }

  /**
   * Psych parity (`Paths.modFolders` in source-p): resolves `key` against the active Psych mod's
   * directory first, then the shared `mods/` root. Psych mods call this from HScript snippets
   * (e.g. Show Time!'s custom window icon); a missing function there aborts the whole snippet.
   */
  public static function modFolders(key:String):String
  {
    final mod:String = funkin.modding.psych.PsychMods.currentMod();
    if (mod.length > 0 && sys.FileSystem.exists('mods/$mod/$key')) return 'mods/$mod/$key';
    return 'mods/$key';
  }

  /**
   * Gets the path to an `Inst.mp3/ogg` song instrumental from songs:assets/songs/`song`/
   * @param song name of the song to get instrumental for
   * @param suffix any suffix to add to end of song name, used for `-erect` variants usually
   * @param withExtension if it should return with the audio file extension `.mp3` or `.ogg`.
   * @return String
   */
  public static function inst(song:String, ?suffix:String = '', withExtension:Bool = true):String
  {
    var ext:String = withExtension ? '.${Constants.EXT_SOUND}' : '';
    return songAudioId('${song.toLowerCase()}/Inst$suffix$ext');
  }

  /**
   * Resolve Psych song audio from the mod's filesystem layout.
   */
  public static function psychSongAudioPath(song:String, fileName:String):Null<String>
  {
    return PsychModHandler.findSongAudioPath(song, fileName);
  }

  /**
   * Cheap pre-decode guard. Rejects files that are clearly not decodable audio so we
   * never hand them to `Sound.fromFile`, whose underlying decoder can crash *natively*
   * (uncatchable by a Haxe `try/catch`) on a bad / non-audio file. That surfaces as a
   * silent game exit during song loading for songs that ship a corrupt audio file.
   *
   * We only reject obviously-wrong inputs (missing, a directory, or a header that is
   * not a known audio container). A valid-looking-but-corrupt body is still passed
   * through and wrapped in a `try/catch` in `psychSongSound`.
   */
  public static function isLikelyAudioFile(path:String):Bool
  {
    #if sys
    if (path == null) return false;
    if (!FileSystem.exists(path) || FileSystem.isDirectory(path)) return false;
    try
    {
      var f = File.read(path, true);
      var head = f.read(16);
      f.close();
      if (head == null || head.length < 4) return false;
      if (head.getString(0, 4) == "OggS") return true;   // Ogg Vorbis / Opus
      if (head.getString(0, 4) == "fLaC") return true;   // FLAC
      if (head.getString(0, 4) == "RIFF" && head.length >= 12 && head.getString(8, 4) == "WAVE") return true; // WAV
      if (head.getString(0, 3) == "ID3") return true;    // MP3 with ID3 tag
      if (head.get(0) == 0xFF && (head.get(1) & 0xE0) == 0xE0) return true; // MP3 frame sync
      return false;
    }
    catch (e:Dynamic)
    {
      return false;
    }
    #else
    return true;
    #end
  }

  /**
   * Load and cache Psych song audio, matching source-p's filesystem-backed song sounds.
   */
  public static function psychSongSound(song:String, fileName:String):Null<Sound>
  {
    #if sys
    var path:Null<String> = psychSongAudioPath(song, fileName);
    if (path == null) return null;

    // Guard against handing a non-audio / corrupt file to `Sound.fromFile`, whose
    // decoder can crash natively (uncatchable by Haxe `try/catch`) and abort the whole
    // loading screen. Returning null here lets `LoadingState.checkLoadSong` skip the
    // track instead of feeding the bad file to the decoder.
    if (!isLikelyAudioFile(path))
    {
      trace('[Paths] 音轨不是合法音频文件，跳过直读（歌=$song 文件=$fileName）：$path');
      return null;
    }

    var sound:Null<Sound> = psychSongAudioCache.get(path);
    if (sound == null)
    {
      try
      {
        sound = Sound.fromFile(path);
      }
      catch (error:Dynamic)
      {
        // Recoverable Haxe-level decode failure (e.g. unsupported format). The decoder's
        // native crash can't be caught here, but this covers the catchable cases.
        trace('[Paths] Sound.fromFile 解码失败（歌=$song 文件=$fileName）：$path (${Std.string(error)})');
        sound = null;
      }
      if (sound != null) psychSongAudioCache.set(path, sound);
    }
    return sound;
    #else
    return null;
    #end
  }

  public static function image(key:String, ?library:String):String
  {
    return getPath('images/$key.png', IMAGE, library);
  }

  public static function font(key:String):String
  {
    return 'assets/fonts/$key';
  }

  /**
   * The single TTF font the whole UI is drawn with.
   *
   * `Atlas.ttf` is MiSans, weight Bold. It carries ~29.5k glyphs and covers CJK, unlike the pixel
   * font it replaced — which only looked right at its own size and had no CJK coverage of its own.
   *
   * **Everywhere use {@link UI_FONT_PATH}** (an asset path) rather than any of the names below —
   * see {@link uiFontFamily} for why the path is the only form that always works. The name
   * constants are kept for documentation and for mod-facing compatibility only.
   *
   * - {@link UI_FONT_FILE} — the bare file name.
   * - {@link UI_FONT_PATH} — `assets/fonts/<file>`, the form to actually pass around.
   * - {@link UI_FONT_FAMILY} — the family name per the TTF's name table (name ID 1).
   */
  public static inline final UI_FONT_FILE:String = 'Atlas.ttf';

  /**
   * The family name of {@link UI_FONT_FILE}, as registered by lime from the font's own metadata.
   *
   * **This is the family name only — `MiSans`, not `MiSans Bold`.** `Bold` is the file's
   * subfamily (name ID 2) / full name (name ID 4); OpenFL resolves a `TextFormat.font` against
   * family names, so passing `'MiSans Bold'` finds nothing, silently falls back to the engine
   * default, and every Chinese character renders as a blank box. Verified against the TTF:
   * name ID 1 = `MiSans`, name ID 2 = `Bold`, name ID 4 = `MiSans Bold`.
   *
   * If the font file is ever swapped, re-check this with:
   * `python -c "from fontTools.ttLib import TTFont; f=TTFont('assets/fonts/X.ttf'); print({r.toUnicode() for r in f['name'].names if r.nameID==1})"`
   *
   * @see UI_FONT_FILE
   */
  public static inline final UI_FONT_FAMILY:String = 'MiSans';

  /**
   * The legacy family name some mods / stylesheets still ask for.
   *
   * The chart-editor / stage-editor style sheets under `assets/exclude/data/ui` and a few
   * Lua/hscript mods spell out `'MiSans Bold'`. That name never resolved, so those call sites have
   * always been falling back to the default font. Everything in this repo should use
   * {@link UI_FONT_FAMILY}; this constant only exists to document why the string still appears in
   * data files.
   *
   * @see UI_FONT_FAMILY
   */
  public static inline final UI_FONT_FAMILY_LEGACY:String = 'MiSans Bold';

  /**
   * The UI font, as an asset path.
   * @see UI_FONT_FILE
   */
  public static inline function uiFont():String
  {
    return font(UI_FONT_FILE);
  }

  /**
   * The UI font asset path as a **compile-time constant**, for `inline` fields such as
   * `FlatUI.FONT` that cannot call a function.
   *
   * Must stay equal to `uiFont()`; `uiFont()` itself just builds this string from
   * {@link UI_FONT_FILE}.
   */
  public static inline final UI_FONT_PATH:String = 'assets/fonts/Atlas.ttf';

  /**
   * The one string to hand to HaxeUI's `fontName` / `customStyle.fontName` / CSS `font-name`.
   *
   * **It returns the wide form resolved to an asset path, and that is deliberate — do not
   * "clean it up" into {@link UI_FONT_FAMILY}.**
   *
   * HaxeUI 后端 (`haxeui-flixel/haxe/ui/backend/AssetsImpl.hx#getFontInternal`) 对传进来的
   * 字符串只做一件事：
   *
   * ```
   * if (isEmbeddedFont(id) && Assets.exists(id, AssetType.FONT)) fontName = Assets.getFont(id).fontName;
   * else                                                          fontName = id;
   * ```
   *
   * 也就是说「资产路径」是它**认得的**形式，而且只有走这条分支才会顺手 `Assets.getFont()`
   * 完成 OpenFL 字体注册。反过来传族名 `'MiSans'`，因为项目启动时并没有谁注册过这个字体
   * （`project.hxp` 的 `addAssetPath` 只把 ttf 放进 lime 的资产表），OpenFL 的
   * `TextEngine.findFont('MiSans')` 找不到就静默回退到默认像素字体 (Nokia，零 CJK) ——
   * 这正是之前「中文全变方块 / 不是 MiSans 了」的成因。
   *
   * 传路径则没有上述前提依赖：exists → getFont → 用返回的 `.fontName`（lime 是从 TTF 的
   * name 表读出来的，即 `MiSans`）去设置字体，一次走通。
   *
   * 同一路径用在 `FlxText.setFormat()` 上也安全：`FlxText.set_font` 认得出路径，会自己
   * 换算出族名。
   *
   * @see uiFont
   * @see UI_FONT_FAMILY
   */
  public static function uiFontFamily():String
  {
    return uiFont();
  }

  /**
   * @deprecated 语义已改：现在返回的是**资产路径**而不是族名（见 {@link uiFontFamily}）。
   * 保留这个别名只是为了让老调用点不用一次性全改。
   */
  public static function uiFontName():String
  {
    return uiFontFamily();
  }

  /** 已解析过的族名缓存，键是字体资产路径。`Font.registerFont()` 不该重复跑。 */
  static final fontFamilyCache:Map<String, String> = [];

  /**
   * 把字体资产路径解析成 `openfl.text.TextFormat.font` 认得的**族名**。
   *
   * 原生 `TextField` 的 `TextFormat.font` 只接受族名（`MiSans`），塞资产路径会被**静默忽略**并
   * 回退到引擎默认字体（Nokia，零 CJK），看起来就像「字体没生效」。而且族名还得**先注册**：
   * `Assets.getFont()` 只是把 ttf 解码成 `Font` 对象，真正让 `TextEngine` 在
   * `Font.__fontByName` 里找到它的是 `Font.registerFont()`。
   *
   * @param path 字体资产路径，如 `assets/fonts/Atlas.ttf`
   * @param fallback 解析失败时返回的族名，默认 {@link UI_FONT_FAMILY}
   */
  public static function fontFamily(path:String, ?fallback:String):String
  {
    final cached:Null<String> = fontFamilyCache.get(path);
    if (cached != null) return cached;

    var name:String = (fallback != null) ? fallback : UI_FONT_FAMILY;

    try
    {
      if (openfl.utils.Assets.exists(path, AssetType.FONT))
      {
        final font:Null<openfl.text.Font> = openfl.utils.Assets.getFont(path);
        if (font != null && font.fontName != null && font.fontName.length > 0)
        {
          openfl.text.Font.registerFont(font);
          name = font.fontName;
        }
      }
    }
    catch (e:Dynamic)
    {
      // 字体读不出来就用 fallback 族名，调用方拿到的永远是可用字符串。
    }

    fontFamilyCache.set(path, name);
    return name;
  }

  /**
   * 该字体是否作为资产一起打包进来了。
   *
   * 原生 `TextField` 上这个值要喂给 `embedFonts`：字体确实是嵌入的就置 true，
   * 否则一旦字体没打进来、`embedFonts` 又是 true，整行文字会直接不显示。
   */
  public static function hasFontAsset(path:String):Bool
  {
    try
    {
      return openfl.utils.Assets.exists(path, AssetType.FONT);
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  public static function ui(key:String, ?library:String):String
  {
    return xml('ui/$key', library);
  }

  public static function getSparrowAtlas(key:String, ?library:String):FlxAtlasFrames
  {
    return FlxAtlasFrames.fromSparrow(image(key, library), file('images/$key.xml', library));
  }

  public static function getAnimateAtlas(key:String, ?library:String, settings:AtlasSpriteSettings):FlxAnimateFrames
  {
    var assetLibrary:String = library ?? "";
    var graphicKey:String = "";

    if (assetLibrary != "")
    {
      graphicKey = Paths.animateAtlas(key, assetLibrary);
    }
    else
    {
      graphicKey = Paths.animateAtlas(key);
    }

    var validatedSettings:AtlasSpriteSettings = {
      swfMode: settings?.swfMode ?? false,
      cacheOnLoad: settings?.cacheOnLoad ?? false,
      filterQuality: settings?.filterQuality ?? MEDIUM,
      spritemaps: settings?.spritemaps ?? null,
      metadataJson: settings?.metadataJson ?? null,
      cacheKey: settings?.cacheKey ?? null,
      uniqueInCache: settings?.uniqueInCache ?? false,
      onSymbolCreate: settings?.onSymbolCreate ?? null,
      applyStageMatrix: settings?.applyStageMatrix ?? false,
      useRenderTexture: settings?.useRenderTexture ?? false
    };

    // Validate asset path.
    if (!Assets.exists('${graphicKey}/Animation.json'))
    {
      throw 'No Animation.json file exists at the specified path (${graphicKey})';
    }

    return FlxAnimateFrames.fromAnimate(graphicKey, validatedSettings.spritemaps, validatedSettings.metadataJson, validatedSettings.cacheKey,
      validatedSettings.uniqueInCache, {
        swfMode: validatedSettings.swfMode,
        cacheOnLoad: validatedSettings.cacheOnLoad,
        filterQuality: validatedSettings.filterQuality,
        onSymbolCreate: validatedSettings.onSymbolCreate
      });
  }

  public static function getPackerAtlas(key:String, ?library:String):FlxAtlasFrames
  {
    return FlxAtlasFrames.fromSpriteSheetPacker(image(key, library), file('images/$key.txt', library));
  }

  /**
   * Psych 的 `Paths.clearUnusedMemory()`：脚本在换场景 / 加载大图前手动卸贴图用。
   *
   * 这个函数在 Psych 里是**公开 API**，模组脚本会直接调。本站以前没有它，HScript 调到就是一个
   * `Null Function Pointer` —— 而且报错只中断当前回调，看起来像「脚本自己写错了」。
   *
   * 只清贴图，不动音频：中途把正在播的歌卸掉是另一个量级的 bug，而 Psych 的调用点
   * 基本都是「准备加载新素材」，贴图才是它真正想释放的东西。
   *
   * `@:keep`：DCE 会把「只在 HScript 里按名字访问」的方法整个删掉，删掉之后字段存在但
   * 值是 null，正是上面那个报错的来源。
   */
  @:keep
  public static function clearUnusedMemory():Void
  {
    try
    {
      FunkinMemory.purgeUnreferencedTextures();
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + 'Paths.clearUnusedMemory: $e');
    }
  }
}

enum abstract PathsFunction(String)
{
  var MUSIC;
  var INST;
  var VOICES;
  var SOUND;
}
