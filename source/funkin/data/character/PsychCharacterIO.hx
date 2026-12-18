package funkin.data.character;

#if sys
import funkin.modding.PsychJson;
import funkin.modding.PsychModHandler;
import funkin.modding.psych.PsychMods;
import funkin.util.FileUtil;
import funkin.util.FileUtil.FileWriteMode;
import haxe.Json;
import haxe.format.JsonPrinter;
import haxe.io.Path;

using StringTools;

/**
 * 角色编辑器用的 Psych 角色文件读写层。
 *
 * Psych 把角色存成 `mods/<mod>/characters/<name>.json`，字段是 `animations` /
 * `image` / `position` / `healthbar_colors` 这一套。引擎运行时会把它翻译成
 * `CharacterData`（见 `PsychModHandler.buildPsychCharacterData`），但那是单向的：
 * 编辑器需要保留作者写在文件里的每一行——包括引擎不认识的字段——所以这里始终操作
 * 原始 `Dynamic`，只改用户真的编辑过的那几个键。
 */
@:nullSafety
class PsychCharacterIO
{
  /**
   * Psych 存放角色 JSON 的目录。
   */
  public static final CHARACTERS_FOLDER:String = 'characters';

  /**
   * 一个可编辑的 Psych 角色文件。
   */
  public static function listCharacters(?modFolder:Null<String>):Array<PsychCharacterEntry>
  {
    var result:Array<PsychCharacterEntry> = [];

    for (key in PsychModHandler.listPsychCharacterKeys())
    {
      var slash:Int = key.lastIndexOf('/');
      if (slash <= 0) continue;

      var mod:String = key.substring(0, slash);
      var name:String = key.substring(slash + 1);

      if (modFolder != null && modFolder.length > 0 && mod.toLowerCase() != modFolder.toLowerCase()) continue;

      result.push({
        modFolder: mod,
        name: name,
        key: key,
        path: pathFor(mod, name)
      });
    }

    return result;
  }

  /**
   * 可以写入角色的模组目录（只列已启用的 Psych 模组）。
   */
  public static function listMods():Array<String>
  {
    var result:Array<String> = [];
    for (mod in PsychMods.enabledDirs())
    {
      if (mod == null || mod.length == 0) continue;
      result.push(mod);
    }
    result.sort(function(a:String, b:String):Int return a.toLowerCase() < b.toLowerCase() ? -1 : (a.toLowerCase() > b.toLowerCase() ? 1 : 0));
    return result;
  }

  /**
   * 角色文件在磁盘上的绝对路径，目录不存在时返回预期路径（保存时会创建目录）。
   */
  public static function pathFor(modFolder:String, name:String):Null<String>
  {
    if (modFolder == null || modFolder.length == 0 || name == null || name.length == 0) return null;

    var modDir:Null<String> = PsychMods.mods(modFolder);
    if (modDir == null) return null;

    return Path.join([modDir, CHARACTERS_FOLDER, '$name.json']);
  }

  /**
   * 读取原始 JSON。文件不存在或解析失败时返回 `null`。
   */
  public static function readRaw(entry:PsychCharacterEntry):Null<Dynamic>
  {
    var path:Null<String> = entry == null ? null : entry.path;
    if (path == null || !FileUtil.fileExists(path)) return null;

    try
    {
      return PsychJson.parse(FileUtil.readStringFromPath(path));
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychCharacterIO] Could not parse "${entry.path}": $e');
      return null;
    }
  }

  /**
   * 写回角色文件。
   *
   * - 第一次保存时留一份 `<name>.json.bak`，反复保存不会覆盖掉最初的版本；
   * - 保留原始 JSON 里所有未被编辑器触碰的字段；
   * - 写完后清掉 Psych 的目录/谱面缓存，让列表和运行时都能看到新文件。
   *
   * @return 出错信息，成功时返回 `null`。
   */
  public static function writeRaw(entry:PsychCharacterEntry, raw:Dynamic):Null<String>
  {
    var path:Null<String> = entry == null ? null : entry.path;
    if (path == null) return '找不到角色文件路径。';
    if (raw == null) return '角色数据为空。';

    try
    {
      FileUtil.createDirIfNotExists(Path.directory(path));

      if (FileUtil.fileExists(path) && !FileUtil.fileExists(path + '.bak'))
      {
        FileUtil.writeStringToPath(path + '.bak', FileUtil.readStringFromPath(path), Force);
      }

      FileUtil.writeStringToPath(path, JsonPrinter.print(raw, '\t'), Force);
      PsychModHandler.clearCaches();
      return null;
    }
    catch (e:Dynamic)
    {
      return '写入失败：$e';
    }
  }

  /**
   * 把文件里的 `animations` 数组取出来（保证是数组）。
   */
  public static function getAnimations(raw:Dynamic):Array<Dynamic>
  {
    if (raw == null) return [];
    var value:Dynamic = Reflect.field(raw, 'animations');
    if (!Std.isOfType(value, Array)) return [];
    return cast value;
  }

  /**
   * 新建角色时的默认 JSON。属性名与 Psych 一致，动画先给一组空壳，
   * 作者填上贴图前缀即可预览。
   */
  public static function makeDefault(name:String):Dynamic
  {
    var image:String = '$CHARACTERS_FOLDER/$name';

    return {
      animations: [
        {anim: 'idle', name: 'idle', fps: 24, loop: false, indices: []},
        {anim: 'singLEFT', name: 'singLEFT', fps: 24, loop: false, indices: []},
        {anim: 'singDOWN', name: 'singDOWN', fps: 24, loop: false, indices: []},
        {anim: 'singUP', name: 'singUP', fps: 24, loop: false, indices: []},
        {anim: 'singRIGHT', name: 'singRIGHT', fps: 24, loop: false, indices: []}
      ],
      image: image,
      scale: 1,
      sing_duration: 4,
      healthbar_colors: [49, 176, 209],
      vocals_file: '',
      no_antialiasing: false,
      position: [0, 0],
      camera_position: [0, 0],
      flip_x: false,
      healthicon: name,
      healthicon_scale: 1
    };
  }

  /**
   * 生成一个稳定的编辑器注册名：`psych:<mod>/<name>`，和 `PsychModHandler` 一致。
   */
  public static function characterId(entry:PsychCharacterEntry):String
  {
    return 'psych:${entry.modFolder}/${entry.name}';
  }
}

/**
 * 一个 Psych 角色文件条目。
 */
typedef PsychCharacterEntry =
{
  /** 所属模组目录（`mods/` 下的文件夹名）。 */
  var modFolder:String;

  /** 文件名（不含 `.json`）。 */
  var name:String;

  /** `<modFolder>/<name>`，与 `PsychModHandler` 的键一致。 */
  var key:String;

  /** 绝对路径。 */
  var path:Null<String>;
}
#end
