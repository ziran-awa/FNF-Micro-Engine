package funkin.ui.debug.stageeditor.handlers;

#if FEATURE_STAGE_EDITOR
import funkin.data.stage.StageData.StageDataCharacter;
import funkin.data.character.PsychCharacterIO;
import funkin.modding.PsychJson;
import funkin.modding.PsychModHandler;
import funkin.modding.psych.PsychMods;
import funkin.play.character.BaseCharacter;
import funkin.play.character.BaseCharacter.CharacterType;
import funkin.ui.debug.stageeditor.handlers.AssetDataHandler.StageEditorObjectData;
import funkin.ui.debug.stageeditor.StageEditorObject;
import funkin.ui.debug.stageeditor.StageEditorState;
import funkin.util.FileUtil;
import funkin.util.FileUtil.FileWriteMode;
import haxe.Json;
import haxe.format.JsonPrinter;
import haxe.io.Path;
import openfl.display.BitmapData;

using StringTools;

/**
 * Psych 舞台 JSON 与舞台编辑器之间的转换层。
 *
 * Psych 的舞台文件（`mods/<mod>/stages/<name>.json`）里，角色/相机是固定字段，
 * 布景可以放在 `objects` 数组里（`sprite` / `animatedSprite` / `square`）。
 * 编辑器内部用的是 V-Slice 的 `StageData`，这里负责两边的互转，并把原始对象挂在
 * `StageEditorObject.psychRawObject` 上——保存时只改已知字段，作者写的 `filters`、
 * `order` 等自定义键不会被抹掉。
 */
@:access(funkin.ui.debug.stageeditor.StageEditorState)
class PsychStageIO
{
  public static final STAGES_FOLDER:String = 'stages';

  /**
   * 角色在 `_editorMeta` 里的默认值。
   */
  public static final DEFAULT_CAST:Map<String, String> = [
    'bf' => 'bf',
    'gf' => 'gf',
    'dad' => 'dad'
  ];

  /**
   * 舞台编辑器里三个角色的基础相机偏移（Psych 的 `camera_*` 是在这之上追加的）。
   */
  static final BASE_CAMERA_OFFSETS:Map<CharacterType, Array<Float>> = [
    CharacterType.BF => [-100.0, -100.0],
    CharacterType.GF => [0.0, 0.0],
    CharacterType.DAD => [150.0, -100.0]
  ];

  public static function listStages(?modFolder:Null<String>):Array<PsychStageEntry>
  {
    var result:Array<PsychStageEntry> = [];

    for (key in PsychModHandler.listPsychStageKeys())
    {
      var slash:Int = key.lastIndexOf('/');
      if (slash <= 0) continue;

      var mod:String = key.substring(0, slash);
      var name:String = key.substring(slash + 1);
      if (modFolder != null && modFolder.length > 0 && mod.toLowerCase() != modFolder.toLowerCase()) continue;

      result.push({modFolder: mod, name: name, key: key, path: pathFor(mod, name)});
    }

    result.sort(function(a, b)
    {
      var ma:String = a.modFolder.toLowerCase();
      var mb:String = b.modFolder.toLowerCase();
      if (ma != mb) return ma < mb ? -1 : 1;
      var na:String = a.name.toLowerCase();
      var nb:String = b.name.toLowerCase();
      return na == nb ? 0 : (na < nb ? -1 : 1);
    });

    return result;
  }

  public static function listMods():Array<String>
  {
    var result:Array<String> = [];
    for (mod in PsychMods.enabledDirs())
    {
      if (mod != null && mod.length > 0) result.push(mod);
    }
    result.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : (a.toLowerCase() > b.toLowerCase() ? 1 : 0));
    return result;
  }

  public static function pathFor(modFolder:String, name:String):Null<String>
  {
    if (modFolder == null || modFolder.length == 0 || name == null || name.length == 0) return null;

    var modDir:Null<String> = PsychMods.mods(modFolder);
    if (modDir == null) return null;

    return Path.join([modDir, STAGES_FOLDER, '$name.json']);
  }

  public static function entryForKey(key:String):Null<PsychStageEntry>
  {
    if (key == null) return null;
    var slash:Int = key.lastIndexOf('/');
    if (slash <= 0) return null;
    var mod:String = key.substring(0, slash);
    var name:String = key.substring(slash + 1);
    return {modFolder: mod, name: name, key: key, path: pathFor(mod, name)};
  }

  public static function readRaw(entry:PsychStageEntry):Null<Dynamic>
  {
    var path:Null<String> = entry == null ? null : entry.path;
    if (path == null || !FileUtil.fileExists(path)) return null;

    try
    {
      return PsychJson.parse(FileUtil.readStringFromPath(path));
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PsychStageIO] Could not parse "$path": $e');
      return null;
    }
  }

  public static function characterFromMeta(raw:Dynamic, role:String):Null<String>
  {
    if (raw == null) return null;
    var meta:Dynamic = Reflect.field(raw, '_editorMeta');
    if (meta == null) return null;
    var value:Dynamic = Reflect.field(meta, role);
    if (value == null) return null;
    var name:String = Std.string(value);
    return name.length > 0 ? name : null;
  }

  /**
   * 把 Psych 舞台里记录的角色名解析成引擎可以 fetch 的角色 id。
   * 优先同模组，其次全模组搜索，最后当作内置角色返回。
   */
  public static function resolveCharacterId(modFolder:String, name:Null<String>):Null<String>
  {
    if (name == null || name.length == 0) return null;
    if (name.startsWith('psych:')) return name;

    if (modFolder != null && modFolder.length > 0)
    {
      for (entry in PsychCharacterIO.listCharacters(modFolder))
      {
        if (entry.name == name) return 'psych:$modFolder/$name';
      }
    }

    for (entry in PsychCharacterIO.listCharacters())
    {
      if (entry.name == name) return 'psych:${entry.modFolder}/${entry.name}';
    }

    return name;
  }

  // ---------------------------------------------------------------- 读入编辑器

  /**
   * 把一个 Psych 舞台读进舞台编辑器。
   *
   * 不走 `StageDataHandler.loadFromDataRaw()`：那个函数要求 `directory` 是已加载的
   * lime 资源库，而 Psych 的 `directory` 只是 `images/` 下的子目录，会直接退化成空舞台。
   */
  public static function loadIntoEditor(state:StageEditorState, key:String):Bool
  {
    var entry:Null<PsychStageEntry> = entryForKey(key);
    if (entry == null) return false;

    var raw:Dynamic = readRaw(entry);
    if (raw == null)
    {
      state.notifyChange('打开 Psych 舞台', '读不到 ${entry.name}.json。', true);
      return false;
    }

    state.clearAssets();
    state.bitmaps.clear();
    state.psychStageSource = entry;
    state.psychStageRaw = raw;

    state.stageName = entry.name;
    state.stageZoom = readFloat(raw, 'defaultZoom', 1.0);
    var directory:Null<String> = readString(raw, 'directory');
    state.stageFolder = (directory != null && directory.length > 0) ? directory : 'shared';

    // 角色位置与相机偏移。
    var data:funkin.data.stage.StageData = new funkin.data.stage.StageData();
    data.name = entry.name;
    data.cameraZoom = state.stageZoom;
    data.cameraSpeed = readFloat(raw, 'camera_speed', 1.0);
    data.directory = state.stageFolder;

    var hideGf:Bool = readBool(raw, 'hide_girlfriend', false);
    data.characters = {
      bf: makeCharacter(raw, 'boyfriend', CharacterType.BF, 1.0, 300),
      dad: makeCharacter(raw, 'opponent', CharacterType.DAD, 1.0, 200),
      gf: makeCharacter(raw, 'girlfriend', CharacterType.GF, hideGf ? 0.0 : 1.0, 100)
    };
    data.characters.gf.scroll = [0.95, 0.95];

    StageDataHandler.loadCharDatas(state, data);

    // 布景对象。
    var objects:Dynamic = Reflect.field(raw, 'objects');
    if (Std.isOfType(objects, Array))
    {
      var index:Int = 0;
      for (obj in (cast objects : Array<Dynamic>))
      {
        var spr:Null<StageEditorObject> = objectFromPsych(state, entry, obj, index);
        if (spr != null)
        {
          state.add(spr);
          index++;
        }
      }
    }

    state.updateArray();
    state.sortAssets();
    state.updateMarkerPos();
    state.saved = true;
    // Psych JSON 不能记进 `.fnfs` 的最近文件列表，否则下次从「最近打开」点它会按压缩包去解。
    state.currentFile = '';

    state.notifyChange('已打开 Psych 舞台', '${entry.modFolder}/${entry.name}.json');
    return true;
  }

  static function makeCharacter(raw:Dynamic, field:String, type:CharacterType, alpha:Float, zIndex:Int):StageDataCharacter
  {
    var base:Array<Float> = BASE_CAMERA_OFFSETS.get(type) ?? [0.0, 0.0];
    var cameraField:String = switch (type)
    {
      case BF: 'camera_boyfriend';
      case GF: 'camera_girlfriend';
      case DAD: 'camera_opponent';
      default: 'camera_boyfriend';
    };
    var extra:Array<Float> = readFloatArray(raw, cameraField);
    if (extra.length < 2) extra = [0.0, 0.0];

    var position:Array<Float> = readFloatArray(raw, field);
    if (position.length < 2) position = [0.0, 0.0];

    return {
      zIndex: zIndex,
      scale: 1.0,
      position: position,
      cameraOffsets: [base[0] + extra[0], base[1] + extra[1]],
      alpha: alpha,
      angle: 0.0,
      scroll: type == GF ? [0.95, 0.95] : [1.0, 1.0]
    };
  }

  static function objectFromPsych(state:StageEditorState, entry:PsychStageEntry, raw:Dynamic, index:Int):Null<StageEditorObject>
  {
    var type:String = readString(raw, 'type') ?? 'sprite';
    var image:String = readString(raw, 'image') ?? '';
    var name:String = readString(raw, 'name') ?? (image.length > 0 ? image : 'object$index');

    var scale:Array<Float> = readScale(raw, 'scale');
    if (scale.length < 2) scale = [1.0, 1.0];

    var scroll:Array<Float> = readFloatArray(raw, 'scroll');
    if (scroll.length < 2) scroll = [1.0, 1.0];

    var color:String = normalizeColor(readString(raw, 'color') ?? '#FFFFFF');
    var assetPath:String = image;
    var isSquare:Bool = (type == 'square');

    if (isSquare && image.length == 0)
    {
      assetPath = color;
    }

    var animData:String = '';
    if (!isSquare && image.length > 0)
    {
      var pngPath:Null<String> = resolveImagePath(entry, image, state.stageFolder);
      var bitmap:Null<BitmapData> = pngPath != null ? FileUtil.readBitmapFromPath(pngPath) : null;

      if (bitmap != null)
      {
        state.bitmaps.set(assetPath, bitmap);
        var xmlPath:Null<String> = resolveAnimPath(entry, image, state.stageFolder);
        if (xmlPath != null) animData = FileUtil.readStringFromPath(xmlPath);
      }
      else
      {
        // 贴图缺失时给一个占位方块，至少还能看到对象的位置。
        state.bitmaps.set(assetPath, AssetDataHandler.getDefaultGraphic());
      }
    }
    else if (isSquare)
    {
      state.bitmaps.set(assetPath, AssetDataHandler.getDefaultGraphic());
    }
    else
    {
      // `text` 之类编辑器不认识的 Psych 对象：用占位方块显示位置，
      // 保存时只改 x/y 等公共字段，原始字段不动。
      assetPath = '#FFFFFF';
      state.bitmaps.set(assetPath, AssetDataHandler.getDefaultGraphic());
    }

    var rawAnims:Dynamic = Reflect.field(raw, 'animations');
    var animations:Array<funkin.data.animation.AnimationData> = [];
    var animRawList:Array<Dynamic> = [];
    if (Std.isOfType(rawAnims, Array))
    {
      for (anim in (cast rawAnims : Array<Dynamic>))
      {
        var animName:Null<String> = readString(anim, 'anim');
        if (animName == null || animName.length == 0) continue;

        var offsets:Array<Float> = readFloatArray(anim, 'offsets');
        if (offsets.length < 2) offsets = [0.0, 0.0];
        var indices:Array<Float> = readFloatArray(anim, 'indices');

        animations.push({
          name: animName,
          prefix: readString(anim, 'name') ?? animName,
          offsets: offsets,
          frameRate: Std.int(readFloat(anim, 'fps', 24)),
          looped: readBool(anim, 'loop', false),
          frameIndices: [for (v in indices) Std.int(v)]
        });
        animRawList.push(anim);
      }
    }

    var startingAnimation:String = readString(raw, 'firstAnimation') ?? (animations.length > 0 ? animations[0].name : '');

    var obj:StageEditorObject = new StageEditorObject();
    AssetDataHandler.fromData(obj, {
      name: name,
      assetPath: assetPath,
      animations: animations,
      scale: scale[0] == scale[1] ? Left(scale[0]) : Right(scale),
      position: [readFloat(raw, 'x', 0), readFloat(raw, 'y', 0)],
      alpha: readFloat(raw, 'alpha', 1.0),
      angle: readFloat(raw, 'angle', 0.0),
      zIndex: index * 10,
      danceEvery: 0.0,
      isPixel: !readBool(raw, 'antialiasing', true),
      scroll: scroll,
      color: color,
      blend: '',
      flipX: readBool(raw, 'flipX', false),
      flipY: readBool(raw, 'flipY', false),
      startingAnimation: startingAnimation,
      animData: animData
    });

    obj.psychRawObject = raw;
    obj.psychType = type;
    obj.psychImage = image;
    obj.psychAssetPath = assetPath;
    return obj;
  }

  // ---------------------------------------------------------------- 保存

  /**
   * 用编辑器当前状态更新并写回 Psych 舞台 JSON。
   *
   * @return 出错信息，成功返回 `null`。
   */
  public static function saveFromEditor(state:StageEditorState, entry:PsychStageEntry, raw:Dynamic):Null<String>
  {
    if (entry == null || entry.path == null) return '找不到舞台文件路径。';
    if (raw == null) raw = makeDefault(entry.name);

    writeCharacters(state, raw);
    writeObjects(state, raw);

    Reflect.setField(raw, 'defaultZoom', state.stageZoom);

    // `directory` 是作者写的图片子目录，只有在原文件没写时才用编辑器里的资源库名兜底。
    final existingDirectory:Null<String> = readString(raw, 'directory');
    if (existingDirectory == null || StringTools.trim(existingDirectory).length == 0)
    {
      var directory:String = state.stageFolder == null ? '' : state.stageFolder;
      Reflect.setField(raw, 'directory', directory == 'shared' ? '' : directory);
    }

    try
    {
      var path:String = entry.path;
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

  public static function saveAs(state:StageEditorState, modFolder:String, name:String):Null<String>
  {
    var path:Null<String> = pathFor(modFolder, name);
    if (path == null) return '找不到模组目录。';

    var entry:PsychStageEntry = {modFolder: modFolder, name: name, key: '$modFolder/$name', path: path};
    var raw:Dynamic = state.psychStageRaw;
    if (raw == null) raw = makeDefault(name);

    var problem:Null<String> = saveFromEditor(state, entry, raw);
    if (problem == null)
    {
      state.psychStageSource = entry;
      state.psychStageRaw = raw;
      state.currentFile = '';
      state.saved = true;
    }
    return problem;
  }

  static function writeCharacters(state:StageEditorState, raw:Dynamic):Void
  {
    writeCharacter(state, raw, 'boyfriend', state.bf, CharacterType.BF);
    writeCharacter(state, raw, 'girlfriend', state.gf, CharacterType.GF);
    writeCharacter(state, raw, 'opponent', state.dad, CharacterType.DAD);

    var hideGf:Bool = state.gf == null || state.gf.alpha <= 0.001;
    Reflect.setField(raw, 'hide_girlfriend', hideGf);

    var meta:Dynamic = Reflect.field(raw, '_editorMeta');
    if (meta == null)
    {
      meta = {};
      Reflect.setField(raw, '_editorMeta', meta);
    }
    Reflect.setField(meta, 'boyfriend', psychCharacterName(state.bf));
    Reflect.setField(meta, 'gf', psychCharacterName(state.gf));
    Reflect.setField(meta, 'dad', psychCharacterName(state.dad));
  }

  static function writeCharacter(state:StageEditorState, raw:Dynamic, field:String, char:Null<BaseCharacter>, type:CharacterType):Void
  {
    if (char == null) return;

    Reflect.setField(raw, field, [
      char.feetPosition.x - char.globalOffsets[0],
      char.feetPosition.y - char.globalOffsets[1]
    ]);

    var base:Array<Float> = BASE_CAMERA_OFFSETS.get(type) ?? [0.0, 0.0];
    var offsets:Array<Float> = state.charCamOffsets.get(type) ?? [0.0, 0.0];
    var cameraField:String = switch (type)
    {
      case BF: 'camera_boyfriend';
      case GF: 'camera_girlfriend';
      case DAD: 'camera_opponent';
      default: 'camera_boyfriend';
    };
    Reflect.setField(raw, cameraField, [offsets[0] - base[0], offsets[1] - base[1]]);
  }

  static function psychCharacterName(char:Null<BaseCharacter>):String
  {
    if (char == null) return '';
    var id:String = char.characterId;
    if (id == null) return '';
    if (id.startsWith('psych:'))
    {
      var slash:Int = id.lastIndexOf('/');
      return slash >= 0 ? id.substr(slash + 1) : id.substr(6);
    }
    return id;
  }

  static function writeObjects(state:StageEditorState, raw:Dynamic):Void
  {
    var list:Array<Dynamic> = [];
    var sorted:Array<StageEditorObject> = state.spriteArray.copy();
    sorted.sort(function(a, b) return a.zIndex - b.zIndex);

    for (obj in sorted)
    {
      var data:Dynamic = obj.psychRawObject;
      if (data == null) data = {};

      // 新建对象没有 Psych 元数据：借编辑器自己的位图匹配拿到 assetPath，
      // 否则保存出来会是一个没有 image 的空对象。
      if (obj.psychAssetPath == null || obj.psychAssetPath.length == 0)
      {
        final assetData:StageEditorObjectData = AssetDataHandler.toData(obj);
        obj.psychAssetPath = assetData.assetPath;
      }

      var type:String = obj.psychType != null && obj.psychType.length > 0 ? obj.psychType : inferType(obj);
      Reflect.setField(data, 'type', type);
      Reflect.setField(data, 'name', obj.name);
      Reflect.setField(data, 'x', obj.x);
      Reflect.setField(data, 'y', obj.y);
      Reflect.setField(data, 'scale', [obj.scale.x, obj.scale.y]);
      Reflect.setField(data, 'scroll', [obj.scrollFactor.x, obj.scrollFactor.y]);
      Reflect.setField(data, 'alpha', obj.alpha);
      Reflect.setField(data, 'angle', obj.angle);
      Reflect.setField(data, 'color', '#${obj.color.toWebString()}');

      if (type == 'sprite' || type == 'animatedSprite')
      {
        var image:String = obj.psychImage != null && obj.psychImage.length > 0 ? obj.psychImage : obj.psychAssetPath;
        Reflect.setField(data, 'image', image);
        Reflect.setField(data, 'antialiasing', obj.antialiasing);
        Reflect.setField(data, 'flipX', obj.flipX);
        Reflect.setField(data, 'flipY', obj.flipY);

        if (obj.animDatas.size() > 0)
        {
          var oldAnims:Array<Dynamic> = [];
          var current:Dynamic = Reflect.field(data, 'animations');
          if (Std.isOfType(current, Array)) oldAnims = cast current;

          var anims:Array<Dynamic> = [];
          for (name => anim in obj.animDatas)
          {
            var animData:Dynamic = findRawAnim(oldAnims, anim.name);
            if (animData == null) animData = {};
            Reflect.setField(animData, 'anim', anim.name);
            Reflect.setField(animData, 'name', anim.prefix);
            Reflect.setField(animData, 'fps', anim.frameRate);
            Reflect.setField(animData, 'loop', anim.looped);
            Reflect.setField(animData, 'indices', anim.frameIndices);
            Reflect.setField(animData, 'offsets', anim.offsets);
            anims.push(animData);
          }
          Reflect.setField(data, 'animations', anims);
          Reflect.setField(data, 'firstAnimation', obj.startingAnimation);
        }
      }

      list.push(data);
    }

    Reflect.setField(raw, 'objects', list);
  }

  static function findRawAnim(list:Array<Dynamic>, name:String):Null<Dynamic>
  {
    for (anim in list)
    {
      if (readString(anim, 'anim') == name) return anim;
    }
    return null;
  }

  static function inferType(obj:StageEditorObject):String
  {
    if (obj.psychAssetPath != null && obj.psychAssetPath.startsWith('#')) return 'square';
    if (obj.animDatas.size() > 0) return 'animatedSprite';
    return 'sprite';
  }

  // ---------------------------------------------------------------- 资源解析

  static function resolveImagePath(entry:PsychStageEntry, image:String, directory:String):Null<String>
  {
    return resolveAssetPath(entry, image, directory, 'png');
  }

  static function resolveAnimPath(entry:PsychStageEntry, image:String, directory:String):Null<String>
  {
    var xmlPath:Null<String> = resolveAssetPath(entry, image, directory, 'xml');
    if (xmlPath != null) return xmlPath;
    return resolveAssetPath(entry, image, directory, 'txt');
  }

  static function resolveAssetPath(entry:PsychStageEntry, image:String, directory:String, ext:String):Null<String>
  {
    var modDir:Null<String> = PsychMods.mods(entry.modFolder);
    if (modDir == null) return null;

    var candidates:Array<String> = [];
    var dir:String = directory == null ? '' : StringTools.trim(directory);
    var sub:String = '$dir/$image';

    candidates.push(Path.join([modDir, 'images', '$sub.$ext']));
    candidates.push(Path.join([modDir, 'images', '$image.$ext']));

    var sharedDir:Null<String> = PsychMods.mods();
    if (sharedDir != null)
    {
      candidates.push(Path.join([sharedDir, 'images', '$sub.$ext']));
      candidates.push(Path.join([sharedDir, 'images', '$image.$ext']));
    }

    for (candidate in candidates)
    {
      if (FileUtil.fileExists(candidate)) return candidate;
    }

    // 最后回退到引擎已合并的资源库（内置舞台 / Polymod 覆盖）。
    try
    {
      var assetPath:String = funkin.Paths.image(sub);
      if (openfl.utils.Assets.exists(assetPath)) return null; // 交给调用方的位图占位
    }
    catch (e:Dynamic)
    {
    }

    return null;
  }

  // ---------------------------------------------------------------- 默认值

  public static function makeDefault(name:String):Dynamic
  {
    return {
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
  }

  // ---------------------------------------------------------------- 读值工具

  static function readString(raw:Dynamic, field:String):Null<String>
  {
    if (raw == null || !Reflect.hasField(raw, field)) return null;
    var value:Dynamic = Reflect.field(raw, field);
    return value == null ? null : Std.string(value);
  }

  static function readFloat(raw:Dynamic, field:String, fallback:Float):Float
  {
    var value:Null<String> = readString(raw, field);
    if (value == null) return fallback;
    var parsed:Null<Float> = Std.parseFloat(value);
    return parsed == null ? fallback : parsed;
  }

  static function readBool(raw:Dynamic, field:String, fallback:Bool):Bool
  {
    if (raw == null || !Reflect.hasField(raw, field)) return fallback;
    var value:Dynamic = Reflect.field(raw, field);
    if (value == null) return fallback;
    if (Std.isOfType(value, Bool)) return value;
    var text:String = Std.string(value).toLowerCase();
    return text == '1' || text == 'true';
  }

  static function readFloatArray(raw:Dynamic, field:String):Array<Float>
  {
    if (raw == null || !Reflect.hasField(raw, field)) return [];
    var value:Dynamic = Reflect.field(raw, field);
    if (!Std.isOfType(value, Array)) return [];

    var result:Array<Float> = [];
    for (entry in (cast value : Array<Dynamic>))
    {
      var parsed:Null<Float> = Std.parseFloat(Std.string(entry));
      result.push(parsed == null ? 0.0 : parsed);
    }
    return result;
  }

  /**
   * Psych 的 `scale` 既可能是 `[x, y]`，也可能是单个数字（手写舞台常见）。
   */
  static function readScale(raw:Dynamic, field:String):Array<Float>
  {
    if (raw == null || !Reflect.hasField(raw, field)) return [];
    var value:Dynamic = Reflect.field(raw, field);

    if (Std.isOfType(value, Array)) return readFloatArray(raw, field);

    var parsed:Null<Float> = Std.parseFloat(Std.string(value));
    return parsed == null ? [] : [parsed, parsed];
  }

  /**
   * Psych 的颜色字段有 `#RRGGBB`、`0xRRGGBB`、纯十六进制几种写法，统一成 `#RRGGBB`。
   */
  static function normalizeColor(value:String):String
  {
    var result:String = StringTools.trim(value);
    if (result.length == 0) return '#FFFFFF';

    if (result.startsWith('0x') || result.startsWith('0X')) result = '#' + result.substr(2);
    else if (!result.startsWith('#')) result = '#' + result;

    return result;
  }
}

typedef PsychStageEntry =
{
  var modFolder:String;
  var name:String;
  var key:String;
  var path:Null<String>;
}
#end
