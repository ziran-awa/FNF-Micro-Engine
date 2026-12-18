package funkin.modding.psych;

#if sys
import funkin.modding.ModRegistry;
import funkin.modding.PsychModHandler;
import funkin.util.FileUtil;
import funkin.util.FileUtil.FileWriteMode;
import haxe.format.JsonPrinter;
import haxe.io.Path;

using StringTools;

/**
 * 「新建 Psych 模组」向导的落盘逻辑。
 *
 * 目录结构对齐 Psych Engine（`source-p/backend/Mods.hx` 会把 `mods/` 下每个非内容文件夹
 * 都当作模组；内容是按 Psych 的约定分目录查找的）：
 *
 * ```
 * mods/<模组>/
 *   pack.json
 *   data/                 铺面、事件（data/<歌>/<歌>-<难度>.json）
 *   songs/                Inst.ogg / Voices.ogg（songs/<歌>/）
 *   images/
 *     characters/         角色贴图
 *     stages/             舞台贴图
 *     noteSkins/          音符皮肤
 *   characters/           Psych 角色 JSON
 *   stages/               Psych 舞台 JSON
 *   weeks/                周目 JSON
 *   custom_events/        自定义事件 Lua
 *   custom_notetypes/     自定义音符 Lua
 *   scripts/              歌曲/全局 Lua
 *   shaders/              自定义 shader
 * ```
 */
@:nullSafety
class PsychModWizard
{
  public static final TEMPLATE_DIRS:Array<String> = [
    'data',
    'songs',
    'music',
    'sounds',
    'videos',
    'fonts',
    'images',
    'images/characters',
    'images/stages',
    'images/noteSkins',
    'characters',
    'stages',
    'weeks',
    'custom_events',
    'custom_notetypes',
    'scripts',
    'shaders'
  ];

  public static function createMod(folderName:String, displayName:String, author:String, description:String, includeSamples:Bool = true):PsychModCreateResult
  {
    final folder:String = sanitizeFolder(folderName);
    if (folder.length == 0) return {dir: null, error: '请填写模组文件夹名。'};
    if (PsychMods.isContentFolder(folder)) return {dir: null, error: '“$folder”是 mods/ 的保留内容目录名，不能作为模组名。'};

    final root:Null<String> = PsychMods.modsRoot();
    if (root == null) return {dir: null, error: '找不到 mods 目录。'};

    final target:String = Path.join([root, folder]);
    if (sys.FileSystem.exists(target))
    {
      if (!sys.FileSystem.isDirectory(target)) return {dir: null, error: '同名文件已存在：$target'};
      if (sys.FileSystem.readDirectory(target).length > 0) return {dir: null, error: '模组文件夹已存在且不为空：$target'};
    }

    final name:String = displayName == null ? '' : StringTools.trim(displayName);
    final title:String = name.length > 0 ? name : folder;
    final authorText:String = author == null ? '' : StringTools.trim(author);
    final descText:String = description == null ? '' : StringTools.trim(description);

    try
    {
      FileUtil.createDirIfNotExists(target);

      for (dir in TEMPLATE_DIRS)
      {
        final path:String = Path.join([target, dir]);
        FileUtil.createDirIfNotExists(path);
        // 空目录在压缩/版本管理里容易丢；放一个占位文件，Psych 不会把它当成内容。
        if (sys.FileSystem.readDirectory(path).length == 0) FileUtil.writeStringToPath(Path.join([path, '.gitkeep']), '', Force);
      }

      writePack(target, title, authorText, descText);
      writeReadme(target, title);

      if (includeSamples)
      {
        writeSampleCharacter(target);
        writeSampleStage(target);
        writeSampleWeek(target);
      }

      ModRegistry.refresh();
      ModRegistry.ensureVSliceMetadataFor(folder);
      PsychModHandler.clearCaches();

      return {dir: target, error: null};
    }
    catch (e:Dynamic)
    {
      return {dir: target, error: '创建模组失败：$e'};
    }
  }

  /**
   * 文件夹名只做最小清洗：去掉路径分隔符和 Windows 不允许的字符，
   * 保留作者写的大小写（Psych 的模组目录名通常就是显示名）。
   */
  public static function sanitizeFolder(value:Null<String>):String
  {
    if (value == null) return '';

    var result:String = StringTools.trim(value);
    for (bad in ['/', '\\', ':', '*', '?', '"', '<', '>', '|'])
    {
      result = result.split(bad).join('_');
    }
    while (result.startsWith('.')) result = result.substr(1);
    while (result.endsWith('.')) result = result.substr(0, result.length - 1);
    return StringTools.trim(result);
  }

  static function writePack(target:String, title:String, author:String, description:String):Void
  {
    final pack:Dynamic = {
      name: title,
      description: description,
      author: author,
      version: '1.0.0',
      restart: false,
      runsGlobally: false,
      color: [255, 255, 255]
    };

    FileUtil.writeStringToPath(Path.join([target, 'pack.json']), JsonPrinter.print(pack, '\t'), Force);
  }

  static function writeReadme(target:String, title:String):Void
  {
    final readme:String = 'Psych Engine 模组：$title\n'
      + '\n'
      + '目录说明（与 Psych 的加载约定一致）：\n'
      + '  data/<歌>/<歌>-<难度>.json   铺面；events.json 为共享事件\n'
      + '  songs/<歌>/Inst.ogg         伴奏；Voices.ogg 人声\n'
      + '  music/                      菜单/过场音乐\n'
      + '  sounds/                     音效\n'
      + '  videos/                     过场视频\n'
      + '  fonts/                      自定义字体\n'
      + '  images/characters/          角色贴图（Sparrow XML/PNG）\n'
      + '  images/stages/              舞台贴图\n'
      + '  images/noteSkins/           音符皮肤\n'
      + '  characters/<角色>.json      Psych 角色定义\n'
      + '  stages/<舞台>.json          Psych 舞台定义\n'
      + '  weeks/<周目>.json           Freeplay/Story 周目\n'
      + '  custom_events/<事件>.lua    自定义事件\n'
      + '  custom_notetypes/<音符>.lua 自定义音符\n'
      + '  scripts/                    歌曲/全局 Lua\n'
      + '  shaders/                    自定义 shader\n'
      + '\n'
      + '可以直接在游戏的调试菜单里用铺面/舞台/角色编辑器打开这些 JSON。\n';

    FileUtil.writeStringToPath(Path.join([target, 'README.txt']), readme, Force);
  }

  static function writeSampleCharacter(target:String):Void
  {
    final character:Dynamic = {
      animations: [
        {anim: 'idle', name: 'template idle', fps: 24, loop: false, indices: []},
        {anim: 'singLEFT', name: 'template singLEFT', fps: 24, loop: false, indices: []},
        {anim: 'singDOWN', name: 'template singDOWN', fps: 24, loop: false, indices: []},
        {anim: 'singUP', name: 'template singUP', fps: 24, loop: false, indices: []},
        {anim: 'singRIGHT', name: 'template singRIGHT', fps: 24, loop: false, indices: []}
      ],
      image: 'characters/template',
      scale: 1,
      sing_duration: 4,
      healthbar_colors: [49, 176, 209],
      vocals_file: '',
      no_antialiasing: false,
      position: [0, 0],
      camera_position: [0, 0],
      flip_x: false,
      healthicon: 'template',
      healthicon_scale: 1
    };

    FileUtil.writeStringToPath(Path.join([target, 'characters', 'template.json']), JsonPrinter.print(character, '\t'), Force);
  }

  static function writeSampleStage(target:String):Void
  {
    final stage:Dynamic = {
      directory: '',
      defaultZoom: 0.9,
      isPixelStage: false,
      stageUI: 'normal',
      boyfriend: [770, 100],
      girlfriend: [400, 130],
      opponent: [100, 100],
      hide_girlfriend: false,
      camera_boyfriend: [0, 0],
      camera_opponent: [0, 0],
      camera_girlfriend: [0, 0],
      camera_speed: 1,
      objects: [],
      _editorMeta: {dad: 'dad', gf: 'gf', boyfriend: 'bf'}
    };

    FileUtil.writeStringToPath(Path.join([target, 'stages', 'template.json']), JsonPrinter.print(stage, '\t'), Force);
  }

  static function writeSampleWeek(target:String):Void
  {
    final week:Dynamic = {
      songs: [],
      title: 'Template',
      weekBackground: '',
      weekBefore: '',
      storyName: 'Template',
      difficulties: 'easy,normal,hard',
      startUnlocked: true,
      hiddenUntilUnlocked: false,
      hideStoryMode: false,
      hideFreeplay: true
    };

    FileUtil.writeStringToPath(Path.join([target, 'weeks', 'template.json']), JsonPrinter.print(week, '\t'), Force);
  }
}

typedef PsychModCreateResult =
{
  /** 创建成功的模组绝对路径；失败时为 `null`。 */
  var dir:Null<String>;

  /** 出错信息；成功时为 `null`。 */
  var error:Null<String>;
}
#end
