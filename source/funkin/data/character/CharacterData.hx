package funkin.data.character;

import funkin.data.animation.AnimationData;
import funkin.modding.events.ScriptEvent;
import funkin.modding.events.ScriptEventDispatcher;
import funkin.play.character.ScriptedCharacter.ScriptedAnimateAtlasCharacter;
import funkin.play.character.ScriptedCharacter.ScriptedBaseCharacter;
import funkin.play.character.ScriptedCharacter.ScriptedMultiSparrowCharacter;
import funkin.play.character.ScriptedCharacter.ScriptedMultiAnimateAtlasCharacter;
import funkin.play.character.ScriptedCharacter.ScriptedPackerCharacter;
import funkin.play.character.ScriptedCharacter.ScriptedSparrowCharacter;
import funkin.play.character.AnimateAtlasCharacter;
import funkin.play.character.BaseCharacter;
import funkin.play.character.SparrowCharacter;
import funkin.play.character.MultiSparrowCharacter;
import funkin.play.character.MultiAnimateAtlasCharacter;
import funkin.play.character.PackerCharacter;
import funkin.modding.PsychModHandler;
import funkin.util.assets.DataAssets;
import funkin.util.VersionUtil;
import haxe.Json;
import flixel.graphics.frames.FlxFrame;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.frames.FlxImageFrame;

@:nullSafety
class CharacterDataParser
{
  /**
   * The current version string for the stage data format.
   * Handle breaking changes by incrementing this value
   * and adding migration to the `migrateStageData()` function.
   *
   * - Version 1.0.1 adds `death.cameraOffsets`
   */
  public static final CHARACTER_DATA_VERSION:String = '1.0.1';

  /**
   * The current version rule check for the stage data format.
   */
  public static final CHARACTER_DATA_VERSION_RULE:String = '1.0.x';

  static final characterCache:Map<String, CharacterData> = new Map<String, CharacterData>();
  static final characterScriptedClass:Map<String, String> = new Map<String, String>();

  static final DEFAULT_CHAR_ID:String = 'UNKNOWN';

  /**
   * Parses and preloads the game's stage data and scripts when the game starts.
   *
   * If you want to force stages to be reloaded, you can just call this function again.
   */
  public static function loadCharacterCache():Void
  {
    // Clear any stages that are cached if there were any.
    clearCharacterCache();
    log(' INFO '.info() + 'Parsing all entries...');

    //
    // UNSCRIPTED CHARACTERS
    //
    var charIdList:Array<String> = DataAssets.listDataFilesInPath('characters/');
    var unscriptedCharIds:Array<String> = charIdList.filter(function(charId:String):Bool
    {
      return !characterCache.exists(charId);
    });
    log('Fetching data for ${unscriptedCharIds.length} characters...');
    for (charId in unscriptedCharIds)
    {
      try
      {
        var charData:Null<CharacterData> = parseCharacterData(charId);
        if (charData != null)
        {
          log('Loaded character "${charId}"');
          characterCache.set(charId, charData);
        }
      }
      catch (e)
      {
        // Assume error was already logged.
        continue;
      }
    }

    //
    // PSYCH ENGINE CHARACTERS
    //
    // Psych mods ship characters in their own schema at `characters/<id>.json`, which the data
    // asset scan above cannot see. They are read straight from the mod instead.
    #if sys
    var psychKeys:Array<String> = PsychModHandler.listPsychCharacterKeys();
    log(' INFO '.info() + 'Parsing ${psychKeys.length} Psych Engine character(s)...');

    for (key in psychKeys)
    {
      var charId:String = PsychModHandler.characterIdForPsychKey(key);
      if (characterCache.exists(charId)) continue;

      try
      {
        var charData:Null<CharacterData> = PsychModHandler.readPsychCharacter(key);
        if (charData != null)
        {
          log('Loaded Psych Engine character "${charId}"');
          characterCache.set(charId, charData);
        }
      }
      catch (e:Dynamic)
      {
        log(' ERROR '.error() + 'Failed to load Psych Engine character "$key": $e');
        continue;
      }
    }
    #end

    //
    // CODENAME ENGINE CHARACTERS
    //
    // Codename stores characters as XML in `data/characters/`. They are translated into the same
    // `CharacterData` the Psych ones produce (`CodenameModHandler.readCharacter`), so the id
    // scheme and everything downstream - `PlayState`, health icons, camera offsets - are shared.
    #if sys
    var codenameKeys:Array<String> = funkin.modding.CodenameModHandler.listCharacterKeys();
    if (codenameKeys.length > 0) log(' INFO '.info() + 'Parsing ${codenameKeys.length} Codename Engine character(s)...');

    for (key in codenameKeys)
    {
      var charId:String = PsychModHandler.characterIdForPsychKey(key);
      if (characterCache.exists(charId)) continue;

      try
      {
        var charData:Null<CharacterData> = funkin.modding.CodenameModHandler.readCharacter(key);
        if (charData != null)
        {
          log('Loaded Codename Engine character "${charId}"');
          characterCache.set(charId, charData);
        }
      }
      catch (e:Dynamic)
      {
        log(' ERROR '.error() + 'Failed to load Codename Engine character "$key": $e');
        continue;
      }
    }
    #end

    //
    // SCRIPTED CHARACTERS
    //

    // Fuck I wish scripted classes supported static functions.

    var scriptedCharClassNames1:Array<String> = ScriptedSparrowCharacter.listScriptClasses();
    if (scriptedCharClassNames1.length > 0)
    {
      log('Instantiating ${scriptedCharClassNames1.length} (Sparrow) scripted characters...');
      for (charCls in scriptedCharClassNames1)
      {
        try
        {
          var character:SparrowCharacter = ScriptedSparrowCharacter.scriptInit(charCls, DEFAULT_CHAR_ID);
          log('Loaded character ${character.characterName} (scripted: $charCls)');
          characterScriptedClass.set(character.characterId, charCls);
        }
        catch (e)
        {
          log(' ERROR '.error() + 'Failed to initialize scripted Sparrow character: $charCls');
          log(' ERROR '.error() + '$e');
        }
      }
    }

    var scriptedCharClassNames2:Array<String> = ScriptedPackerCharacter.listScriptClasses();
    if (scriptedCharClassNames2.length > 0)
    {
      log('Instantiating ${scriptedCharClassNames2.length} (Packer) scripted characters...');
      for (charCls in scriptedCharClassNames2)
      {
        try
        {
          var character:PackerCharacter = ScriptedPackerCharacter.scriptInit(charCls, DEFAULT_CHAR_ID);
          log('Loaded character ${character.characterName} (scripted: $charCls)');
          characterScriptedClass.set(character.characterId, charCls);
        }
        catch (e)
        {
          log(' ERROR '.error() + 'Failed to initialize scripted Packer character: $charCls');
          log(' ERROR '.error() + '$e');
        }
      }
    }

    var scriptedCharClassNames3:Array<String> = ScriptedMultiSparrowCharacter.listScriptClasses();
    if (scriptedCharClassNames3.length > 0)
    {
      log('Instantiating ${scriptedCharClassNames3.length} (Multi-Sparrow) scripted characters...');
      for (charCls in scriptedCharClassNames3)
      {
        try
        {
          var character:MultiSparrowCharacter = ScriptedMultiSparrowCharacter.scriptInit(charCls, DEFAULT_CHAR_ID);
          log('Loaded character ${character.characterName} (scripted: $charCls)');
          characterScriptedClass.set(character.characterId, charCls);
        }
        catch (e)
        {
          log(' ERROR '.error() + 'Failed to initialize scripted Multi-Sparrow character: $charCls');
          log(' ERROR '.error() + '$e');
        }
      }
    }

    var scriptedCharClassNames4:Array<String> = ScriptedAnimateAtlasCharacter.listScriptClasses();
    if (scriptedCharClassNames4.length > 0)
    {
      log('Instantiating ${scriptedCharClassNames4.length} (Animate Atlas) scripted characters...');
      for (charCls in scriptedCharClassNames4)
      {
        try
        {
          var character:AnimateAtlasCharacter = ScriptedAnimateAtlasCharacter.scriptInit(charCls, DEFAULT_CHAR_ID);
          log('Loaded character ${character.characterName} (scripted: $charCls)');
          characterScriptedClass.set(character.characterId, charCls);
        }
        catch (e)
        {
          log(' ERROR '.error() + 'Failed to initialize scripted Animate Atlas character: $charCls');
          log(' ERROR '.error() + '$e');
        }
      }
    }

    var scriptedCharClassNames5:Array<String> = ScriptedMultiAnimateAtlasCharacter.listScriptClasses();
    if (scriptedCharClassNames5.length > 0)
    {
      log('Instantiating ${scriptedCharClassNames5.length} (Multi-Animate Atlas) scripted characters...');
      for (charCls in scriptedCharClassNames5)
      {
        try
        {
          var character:MultiAnimateAtlasCharacter = ScriptedMultiAnimateAtlasCharacter.scriptInit(charCls, DEFAULT_CHAR_ID);
          log('Loaded character ${character.characterName} (scripted: $charCls)');
          characterScriptedClass.set(character.characterId, charCls);
        }
        catch (e)
        {
          log(' ERROR '.error() + 'Failed to initialize scripted Multi-Animate Atlas character: $charCls');
          log(' ERROR '.error() + '$e');
        }
      }
    }

    // NOTE: Only instantiate the ones not populated above.
    // ScriptedBaseCharacter.listScriptClasses() will pick up scripts extending the other classes.
    var scriptedCharClassNames:Array<String> = ScriptedBaseCharacter.listScriptClasses();
    scriptedCharClassNames = scriptedCharClassNames.filter(function(charCls:String):Bool
    {
      return !(scriptedCharClassNames1.contains(charCls)
        || scriptedCharClassNames2.contains(charCls)
        || scriptedCharClassNames3.contains(charCls)
        || scriptedCharClassNames4.contains(charCls)
        || scriptedCharClassNames5.contains(charCls));
    });

    if (scriptedCharClassNames.length > 0)
    {
      log('Instantiating ${scriptedCharClassNames.length} (Base) scripted characters...');
      for (charCls in scriptedCharClassNames)
      {
        var character:BaseCharacter = ScriptedBaseCharacter.scriptInit(charCls, DEFAULT_CHAR_ID, Custom);
        if (character == null)
        {
          log(' ERROR '.error() + 'Failed to initialize scripted character: $charCls');
          continue;
        }
        else
        {
          log('Loaded character ${character.characterName} (scripted: $charCls)');
          characterScriptedClass.set(character.characterId, charCls);
        }
      }
    }

    log(' INFO '.info() + 'Successfully loaded ${characterCache.size()} stages.');
  }

  /**
   * 把一个角色的数据登记进缓存。
   *
   * 角色编辑器在保存前就要预览正在编辑的 JSON，而预览走的是
   * `fetchCharacter()` → `fetchCharacterData()` 的缓存路径；没有这一步时，
   * 编辑器只能看到上次启动时读到的旧数据（或根本读不到新建的角色）。
   *
   * @param charId 角色 id（Psych 角色为 `psych:<mod>/<name>`）。
   * @param data 要登记的角色数据。
   */
  public static function registerCharacterData(charId:String, data:CharacterData):Void
  {
    if (charId == null || charId.length == 0 || data == null) return;
    characterCache.set(charId, data);
  }

  /**
   * Fetches data for a character and returns a BaseCharacter instance,
   * ready to be added to the scene.
   * @param charId The character ID to fetch.
   * @return The character instance, or null if the character was not found.
   */
  public static function fetchCharacter(charId:String, debug:Bool = false):Null<BaseCharacter>
  {
    var charData:Null<CharacterData> = fetchCharacterData(charId);
    if (charId == null || charId == '' || charData == null)
    {
      // Gracefully handle songs that don't use this character,
      // or throw an error if the character is missing.

      if (charId != null && charId != '') trace('Failed to build character, not found in cache: ${charId}');
      return null;
    }

    var charScriptClass:Null<String> = characterScriptedClass.get(charId);

    var char:Null<BaseCharacter> = null;

    if (charScriptClass != null)
    {
      if (charData != null) switch (charData.renderType)
      {
        case CharacterRenderType.AnimateAtlas:
          char = ScriptedAnimateAtlasCharacter.scriptInit(charScriptClass, charId);
        case CharacterRenderType.MultiSparrow:
          char = ScriptedMultiSparrowCharacter.scriptInit(charScriptClass, charId);
        case CharacterRenderType.Sparrow:
          char = ScriptedSparrowCharacter.scriptInit(charScriptClass, charId);
        case CharacterRenderType.Packer:
          char = ScriptedPackerCharacter.scriptInit(charScriptClass, charId);
        case CharacterRenderType.MultiAnimateAtlas:
          char = ScriptedMultiAnimateAtlasCharacter.scriptInit(charScriptClass, charId);
        default:
          // We're going to assume that the script class does the rendering.
          char = ScriptedBaseCharacter.scriptInit(charScriptClass, charId, CharacterRenderType.Custom);
      }
    }
    else
    {
      if (charData != null) switch (charData.renderType)
      {
        case CharacterRenderType.AnimateAtlas:
          char = new AnimateAtlasCharacter(charId);
        case CharacterRenderType.MultiSparrow:
          char = new MultiSparrowCharacter(charId);
        case CharacterRenderType.Sparrow:
          char = new SparrowCharacter(charId);
        case CharacterRenderType.Packer:
          char = new PackerCharacter(charId);
        case CharacterRenderType.MultiAnimateAtlas:
          char = new MultiAnimateAtlasCharacter(charId);
        default:
          trace(' WARNING '.warning() + ' Creating character with undefined renderType ${charData.renderType}');
          char = new BaseCharacter(charId, CharacterRenderType.Custom);
      }
    }

    if (char == null)
    {
      trace('Failed to instantiate character: ${charId}');
      return null;
    }

    trace('Successfully instantiated character (${debug ? 'debug' : 'stable'}): ${charId}');

    char.debug = debug;

    // Call onCreate only in the fetchCharacter() function, not at application initialization.
    ScriptEventDispatcher.callEvent(char, new ScriptEvent(CREATE));

    return char;
  }

  /**
   * Fetches just the character data for a character.
   * @param charId The character ID to fetch.
   * @return The character data, or null if the character was not found.
   */
  public static function fetchCharacterData(charId:String):Null<CharacterData>
  {
    if (charId == null || charId.length == 0) return null;

    var cached:Null<CharacterData> = characterCache.get(charId);
    if (cached != null) return cached;

    var psychKey:Null<String> = PsychModHandler.psychCharacterKeyFromId(charId);

    if (psychKey != null)
    {
      // The id already names "this mod, this file", so read it straight off disk - the startup pass
      // (`loadCharacterCache`) only helps when the id happens to match the file name exactly. A
      // chart spells its cast its own way (`QT` against a `qt.xml` on disk), so the id is first
      // rewritten to the registered spelling and the data is cached under that one id only.
      var canonicalId:String = PsychModHandler.canonicalCharacterId(charId);

      var canonicalCached:Null<CharacterData> = characterCache.get(canonicalId);
      if (canonicalCached != null) return canonicalCached;

      var canonicalKey:Null<String> = PsychModHandler.psychCharacterKeyFromId(canonicalId);
      var modData:Null<CharacterData> = readModCharacter(canonicalKey ?? psychKey);
      if (modData != null) characterCache.set(canonicalId, modData);
      return modData;
    }

    var currentMod:String = funkin.modding.psych.PsychMods.currentMod();
    if (currentMod.length > 0)
    {
      var modCharacterId:String = PsychModHandler.resolvePsychCharacterId(currentMod, charId);
      if (modCharacterId != charId) return fetchCharacterData(modCharacterId);
    }

    // Last resort for a bare name. The current song's mod is only known once `PlayState` boots
    // (`PsychMods.applyCurrentModForSong`), and the key index the resolver above walks is a
    // startup-time cache; a character asked for before either is ready falls through to `null`,
    // and the stage then creates the game's default cast member - the player reports that as
    // "the character is wrong" rather than "the character is missing". A chart that names
    // `guardian` while only one enabled Psych mod ships `characters/guardian.json` has exactly
    // one correct answer, so read it straight off that mod's disk under the owner-qualified id.
    var psychOwner:Null<String> = PsychModHandler.ownerModForCharacter(charId);
    if (psychOwner != null)
    {
      var ownerKey:String = '$psychOwner/$charId';
      var ownerData:Null<CharacterData> = readModCharacter(ownerKey);
      if (ownerData != null)
      {
        characterCache.set(charId, ownerData);
        characterCache.set('psych:$ownerKey', ownerData);
        return ownerData;
      }
    }

    // No mod identity: this is the Freeplay menus asking for a character by bare name to draw its
    // icon. Codename characters are only reachable through their mod, so look the name up across
    // the enabled Codename mods - and only accept it when exactly one of them ships it.
    var codenameKey:Null<String> = funkin.modding.CodenameModHandler.findCharacterKey(charId);
    if (codenameKey != null) return fetchCharacterData(PsychModHandler.characterIdForPsychKey(codenameKey));

    // 按周拆分的资源扩展包（AssetsMod）里的角色：数据本身在 `mods/assetsmod-<周>/data/characters/`
    // 下，由 Polymod 合并进资源池，所以走到这里说明**包没装或没启用**。给一句能直接照做的
    // 提示（哪个包、该装还是该开），而不是让玩家对着一个空白的默认角色猜。
    var assetsModHint:Null<String> = funkin.modding.AssetsModHandler.explainMissingCharacter(charId);
    if (assetsModHint != null)
    {
      log(' WARNING '.warning() + '[Character] ' + assetsModHint);
    }

    return null;
  }

  /**
   * Read a `psych:<mod>/<name>` character from disk, whichever format the mod actually uses.
   *
   * Psych Engine ships characters as `characters/<name>.json` and Codename Engine as
   * `data/characters/<name>.xml`, but both are registered under the same `psych:` id so that
   * everything downstream (`PlayState`, health icons, camera offsets) has one id scheme to deal
   * with. The reader therefore has to understand both, in that order: a mod that has a JSON gets
   * the Psych translation, and only when there is none does the Codename XML translator run.
   *
   * @param psychKey A key of the form `<mod folder>/<character name>`.
   */
  static function readModCharacter(psychKey:String):Null<CharacterData>
  {
    #if sys
    var psychData:Null<CharacterData> = null;
    try
    {
      psychData = PsychModHandler.readPsychCharacter(psychKey);
    }
    catch (e:Dynamic)
    {
      log(' ERROR '.error() + 'Failed to read Psych character "$psychKey": $e');
    }

    if (psychData != null) return psychData;

    return funkin.modding.CodenameModHandler.readCharacter(psychKey);
    #else
    return null;
    #end
  }

  /**
   * Lists all the valid character IDs.
   * @return An array of character IDs.
   */
  public static function listCharacterIds():Array<String>
  {
    return characterCache.keys().array();
  }

  /**
   * Returns the idle frame of a character.
   */
  public static function getCharPixelIconAsset(char:String):Null<FlxFrame>
  {
    var data:Null<CharacterData> = fetchCharacterData(char);
    var iconData:Null<HealthIconData> = data?.healthIcon;
    var iconId:String = iconData?.id ?? char;
    var modFolder:Null<String> = iconData?.modFolder;
    var iconLibrary:Null<String> = null;
    var charPath:Null<String> = null;

    if (modFolder != null)
    {
      var psychAtlas:Null<FlxAtlasFrames> = PsychModHandler.loadPsychIconAtlas(modFolder, iconId);
      if (psychAtlas != null)
      {
        var idleFrame:Null<FlxFrame> = psychAtlas.frames.find(function(frame:FlxFrame):Bool return frame.name.startsWith('idle'));
        return idleFrame == null ? null : FlxImageFrame.fromImage(flixel.graphics.FlxGraphic.fromFrame(idleFrame)).frame;
      }

      var psychGraphic:Null<flixel.graphics.FlxGraphic> = PsychModHandler.loadPsychIconGraphic(modFolder, iconId);
      if (psychGraphic != null) return FlxImageFrame.fromImage(psychGraphic).frame;

      // Base-game fallback must also skip the merged pool: a different mod shipping the same
      // icon name would otherwise be picked for this character.
      var baseFrame:Null<FlxFrame> = PsychModHandler.loadBaseIconFrame(iconId);
      if (baseFrame != null) return baseFrame;

      trace(' WARNING '.warning() + ' Character ${char} has no icon in its owning mod "$modFolder" or the base game.');
      return null;
    }

    // 原版游戏自己就有这个图标（`bf` / `gf` / `dad` ...）→ 直接读原版的。
    //
    // 少了这一步，下面就落到 `Paths.resolveCharacterIcon`，那是**合并后的资源池**：别的模组
    // 只要也放了一张 `icon-bf.png`，原版 bf 的脸就会被它顶掉（「模组里调用原版 bf/gf 的图标，
    // 结果显示成别的模组的」）。

    var baseFrame:Null<FlxFrame> = PsychModHandler.loadBaseIconFrame(iconId);
    if (baseFrame != null) return baseFrame;

    // V-Slice characters never record their owning mod, but when exactly one enabled mod ships
    // this character we can read the icon from that mod instead of the merged pool (where another
    // mod's identically-named icon may win).
    if (charPath == null)
    {
      var ownedFrame:Null<FlxFrame> = PsychModHandler.loadOwnedIconFrame(char, iconId);
      if (ownedFrame != null) return ownedFrame;

      // V-Slice and Psych Engine name their icons differently; `resolveCharacterIcon` handles both.
      charPath = Paths.resolveCharacterIcon(iconId);
    }

    if (charPath == null)
    {
      trace(' WARNING '.warning() + ' Character ${char} has no freeplay icon.');
      return null;
    }

    var isAnimated = Assets.exists(Paths.file('images/$charPath.xml', openfl.utils.AssetType.TEXT, iconLibrary));
    var frame:Null<FlxFrame> = null;

    if (isAnimated)
    {
      var frames = Paths.getSparrowAtlas(charPath, iconLibrary);

      var idleFrame:Null<FlxFrame> = frames.frames.find(function(frame:FlxFrame):Bool
      {
        return frame.name.startsWith('idle');
      });

      if (idleFrame == null)
      {
        trace(' WARNING '.warning() + ' Character ${char} has no idle in their freeplay icon.');
        return null;
      }

      // so, haxe.ui.backend.AssetsImpl uses the parent width and height, which makes the image go crazy when rendered
      // so this is a work around so that it uses the actual width and height
      var imageGraphic = flixel.graphics.FlxGraphic.fromFrame(idleFrame);

      var imageFrame = flixel.graphics.frames.FlxImageFrame.fromImage(imageGraphic);
      frame = imageFrame.frame;
    }
    else
    {
      var imageFrame = flixel.graphics.frames.FlxImageFrame.fromImage(Paths.image(charPath, iconLibrary));
      frame = imageFrame.frame;
    }

    return frame;
  }

  /**
   * Clears the character data cache.
   */
  static function clearCharacterCache():Void
  {
    if (characterCache != null)
    {
      characterCache.clear();
    }
    if (characterScriptedClass != null)
    {
      characterScriptedClass.clear();
    }
  }

  /**
   * Load a character's JSON file and parse its data.
   *
   * A Psych Engine character is read directly from its mod, because Psych's schema differs from
   * V-Slice's (see `PsychModHandler.readPsychCharacter()`).
   *
   * @param charId The character to load.
   * @return The character data, or null if validation failed.
   */
  public static function parseCharacterData(charId:String):Null<CharacterData>
  {
    #if sys
    var psychKey:Null<String> = PsychModHandler.psychCharacterKeyFromId(charId);
    if (psychKey != null)
    {
      var psychData:Null<CharacterData> = PsychModHandler.readPsychCharacter(psychKey);
      if (psychData != null)
      {
        log('Loaded Psych Engine character "${charId}" from "${psychKey}"');
        return psychData;
      }
    }
    #end

    var rawJson:String = loadCharacterFile(charId);

    var charData:Null<CharacterData> = migrateCharacterData(rawJson, charId);

    return validateCharacterData(charId, charData);
  }

  static function loadCharacterFile(charPath:String):String
  {
    var charFilePath:String = Paths.json('characters/${charPath}');
    var rawJson = Assets.getText(charFilePath).trim();

    while (!StringTools.endsWith(rawJson, '}'))
    {
      rawJson = rawJson.substr(0, rawJson.length - 1);
    }

    return rawJson;
  }

  static function migrateCharacterData(rawJson:String, charId:String):Null<CharacterData>
  {
    // If you update the character data format in a breaking way,
    // handle migration here by checking the `version` value.

    try
    {
      var charData:CharacterData = cast Json.parse(rawJson);
      return charData;
    }
    catch (e)
    {
      trace(' Error parsing data for character: ${charId}');
      trace('   ${e}');
      return null;
    }
  }

  /**
   * The default time the character should sing for, in steps.
   * Values that are too low will cause the character to stop singing between notes.
   * Values that are too high will cause the character to hold their singing pose for too long after they're done.
   * @default `8 steps`
   */
  public static final DEFAULT_SINGTIME:Float = 8.0;

  public static final DEFAULT_DANCEEVERY:Float = 1.0;
  public static final DEFAULT_FLIPX:Bool = false;
  public static final DEFAULT_FLIPY:Bool = false;
  public static final DEFAULT_FRAMERATE:Int = 24;
  public static final DEFAULT_ISPIXEL:Bool = false;
  public static final DEFAULT_LOOP:Bool = false;
  public static final DEFAULT_NAME:String = 'Untitled Character';
  public static final DEFAULT_OFFSETS:Array<Float> = [0, 0];
  public static final DEFAULT_HEALTHICON_OFFSETS:Array<Int> = [0, 25];
  public static final DEFAULT_RENDERTYPE:CharacterRenderType = CharacterRenderType.Sparrow;
  public static final DEFAULT_SCALE:Float = 1;
  public static final DEFAULT_SCROLL:Array<Float> = [0, 0];
  public static final DEFAULT_STARTINGANIM:String = 'idle';
  public static final DEFAULT_APPLYSTAGEMATRIX:Bool = false;
  public static final DEFAULT_ANIMTYPE:String = "framelabel";
  public static final DEFAULT_ATLASSETTINGS:funkin.data.stage.StageData.TextureAtlasData = {
    swfMode: true,
    cacheOnLoad: false,
    filterQuality: 1,
    applyStageMatrix: false,
    useRenderTexture: false
  };

  /**
   * Set unspecified parameters to their defaults.
   * If the parameter is mandatory, print an error message.
   * @param id
   * @param input
   * @return The validated character data
   */
  static function validateCharacterData(id:String, input:Null<CharacterData>):Null<CharacterData>
  {
    if (input == null)
    {
      trace('ERROR: Could not parse character data for "${id}".');
      return null;
    }

    if (input.version == null)
    {
      trace('WARN: No semantic version specified for character data file "$id", assuming ${CHARACTER_DATA_VERSION}');
      input.version = CHARACTER_DATA_VERSION;
    }

    if (!VersionUtil.validateVersionStr(input.version, CHARACTER_DATA_VERSION_RULE))
    {
      trace('ERROR: Could not load character data for "$id": bad version (got ${input.version}, expected ${CHARACTER_DATA_VERSION_RULE})');
      return null;
    }

    if (input.name == null)
    {
      trace('WARN: Character data for "$id" missing name');
      input.name = DEFAULT_NAME;
    }

    if (input.renderType == null)
    {
      input.renderType = DEFAULT_RENDERTYPE;
    }

    if (input.assetPath == null)
    {
      trace('ERROR: Could not load character data for "$id": missing assetPath');
      return null;
    }

    if (input.offsets == null)
    {
      input.offsets = DEFAULT_OFFSETS;
    }

    if (input.cameraOffsets == null)
    {
      input.cameraOffsets = DEFAULT_OFFSETS;
    }

    if (input.healthIcon == null)
    {
      input.healthIcon = {
        id: null,
        scale: null,
        flipX: null,
        isPixel: null,
        offsets: null
      };
    }

    if (input.healthIcon.id == null)
    {
      input.healthIcon.id = id;
    }

    if (input.healthIcon.scale == null)
    {
      input.healthIcon.scale = DEFAULT_SCALE;
    }

    if (input.healthIcon.flipX == null)
    {
      input.healthIcon.flipX = DEFAULT_FLIPX;
    }

    if (input.healthIcon.offsets == null)
    {
      input.healthIcon.offsets = DEFAULT_OFFSETS;
    }

    if (input.startingAnimation == null)
    {
      input.startingAnimation = DEFAULT_STARTINGANIM;
    }

    if (input.scale == null)
    {
      input.scale = DEFAULT_SCALE;
    }

    if (input.isPixel == null)
    {
      input.isPixel = DEFAULT_ISPIXEL;
    }

    if (input.healthIcon.isPixel == null)
    {
      input.healthIcon.isPixel = input.isPixel;
    }

    if (input.danceEvery == null)
    {
      input.danceEvery = DEFAULT_DANCEEVERY;
    }

    if (input.singTime == null)
    {
      input.singTime = DEFAULT_SINGTIME;
    }

    if (input.animations == null || input.animations.length == 0)
    {
      trace('ERROR: Could not load character data for "$id": missing animations');
      input.animations = [];
    }

    if (input.flipX == null)
    {
      input.flipX = DEFAULT_FLIPX;
    }

    if (input.applyStageMatrix == null)
    {
      input.applyStageMatrix = DEFAULT_APPLYSTAGEMATRIX;
    }

    if (input.atlasSettings == null)
    {
      input.atlasSettings = DEFAULT_ATLASSETTINGS;
    }

    if (input.animations.length == 0 && input.startingAnimation != null)
    {
      return null;
    }

    for (inputAnimation in input.animations)
    {
      if (inputAnimation.name == null)
      {
        trace('ERROR: Could not load character data for "$id": missing animation name for prop "${input.name}"');
        return null;
      }

      if (inputAnimation.frameRate == null)
      {
        inputAnimation.frameRate = DEFAULT_FRAMERATE;
      }

      if (inputAnimation.offsets == null)
      {
        inputAnimation.offsets = DEFAULT_OFFSETS;
      }

      if (inputAnimation.looped == null)
      {
        inputAnimation.looped = DEFAULT_LOOP;
      }

      if (inputAnimation.flipX == null)
      {
        inputAnimation.flipX = DEFAULT_FLIPX;
      }

      if (inputAnimation.flipY == null)
      {
        inputAnimation.flipY = DEFAULT_FLIPY;
      }

      if (inputAnimation.animType == null)
      {
        inputAnimation.animType = DEFAULT_ANIMTYPE;
      }
    }

    // All good!
    return input;
  }

  static function log(message:String):Void
  {
    trace(' CHARACTER '.bold().bg_note_down() + ' $message');
  }
}

/**
 * Describes the available rendering types for a character.
 */
enum abstract CharacterRenderType(String) from String to String
{
  /**
   * Renders the character using a single spritesheet and XML data.
   */
  public var Sparrow = 'sparrow';

  /**
   * Renders the character using a single spritesheet and TXT data.
   */
  public var Packer = 'packer';

  /**
   * Renders the character using multiple spritesheets and XML data.
   */
  public var MultiSparrow = 'multisparrow';

  /**
   * Renders the character using a single spritesheet of symbols and JSON data.
   */
  public var AnimateAtlas = 'animateatlas';

  /**
   * Renders the character using multiple spritesheets of symbols and JSON data.
   */
  public var MultiAnimateAtlas = 'multianimateatlas';

  /**
   * Renders the character using a custom method.
   */
  public var Custom = 'custom';
}

/**
 * The JSON data schema used to define a character.
 */
typedef CharacterData =
{
  /**
   * The semantic version number of the character data JSON format.
   */
  var version:String;

  /**
   * The readable name of the character.
   */
  var name:String;

  /**
   * The type of rendering system to use for the character.
   * @default sparrow
   */
  var renderType:CharacterRenderType;

  /**
   * Behavior varies by render type:
   * - SPARROW: Path to retrieve both the spritesheet and the XML data from.
   * - PACKER: Path to retrieve both the spritesheet and the TXT data from.
   */
  var assetPath:String;

  /**
   * The scale of the graphic as a float.
   * Pro tip: On pixel-art levels, save the sprites small and set this value to 6 or so to save memory.
   * @default 1
   */
  var scale:Null<Float>;

  /**
   * Optional data about the health icon for the character.
   */
  var healthIcon:Null<HealthIconData>;

  /**
   * Optional data about the death animation for the character.
   */
  var death:Null<DeathData>;

  /**
   * The global offset to the character's position, in pixels.
   * @default [0, 0]
   */
  var offsets:Null<Array<Float>>;

  /**
   * The amount to offset the camera by while focusing on this character.
   * Default value focuses on the character directly.
   * @default [0, 0]
   */
  var cameraOffsets:Array<Float>;

  /**
   * 该数据是否由 Psych 的角色 JSON 转换而来（`PsychModHandler.readPsychCharacter`）。
   * Psych 对 boyfriend 相机 x 偏移做减法而 V-Slice 做加法（见 `Stage.applyPsychCameraQuirk`），
   * 只有 Psych 语义的数据才需要做符号翻转。运行时标记，不来自 JSON。
   */
  @:optional
  var psychSemantics:Null<Bool>;

  /**
   * Setting this to true disables anti-aliasing for the character.
   * @default false
   */
  var isPixel:Null<Bool>;

  /**
   * The frequency at which the character will play its idle animation, in beats.
   * Increasing this number will make the character dance less often.
   * Supports up to `0.25` precision.
   * @default `1.0` on characters
   */
  @:optional
  @:default(1.0)
  var danceEvery:Null<Float>;

  /**
   * The minimum duration that a character will play a note animation for, in beats.
   * If this number is too low, you may see the character start playing the idle animation between notes.
   * If this number is too high, you may see the the character play the sing animation for too long after the notes are gone.
   *
   * Examples:
   * - Daddy Dearest uses a value of `1.525`.
   * @default 1.0
   */
  var singTime:Null<Float>;

  /**
   * An optional array of animations which the character can play.
   */
  var animations:Array<AnimationData>;

  /**
   * If animations are used, this is the name of the animation to play first.
   * @default idle
   */
  var startingAnimation:Null<String>;

  /**
   * Whether or not the whole ass sprite is flipped by default.
   * Useful for characters that could also be played (Pico)
   *
   * @default false
   */
  var flipX:Null<Bool>;

  /**
   * NOTE: This only applies to animate atlas characters.
   *
   * Whether to apply the stage matrix, if it was exported from a symbol instance.
   * Also positions the Texture Atlas as it displays in Animate.
   * Turning this on is only recommended if you prepositioned the character in Animate.
   * For other cases, it should be turned off to act similarly to a normal FlxSprite.
   */
  var applyStageMatrix:Null<Bool>;

  /**
   * Various settings for the prop.
   * Only available for texture atlases.
   */
  @:optional
  var atlasSettings:funkin.data.stage.StageData.TextureAtlasData;
};

/**
 * The JSON data schema used to define the health icon for a character.
 */
typedef HealthIconData =
{
  /**
   * The ID to use for the health icon.
   * @default The character's ID
   */
  var id:Null<String>;

  /**
   * The Psych mod that owns this icon, when it must not be resolved from the shared asset pool.
   */
  @:optional
  var modFolder:Null<String>;

  /**
   * The scale of the health icon.
   */
  var scale:Null<Float>;

  /**
   * Whether to flip the health icon horizontally.
   * @default false
   */
  var flipX:Null<Bool>;

  /**
   * Multiply scale by 6 and disable antialiasing
   * @default false
   */
  var isPixel:Null<Bool>;

  /**
   * The offset of the health icon, in pixels.
   * @default [0, 25]
   */
  var offsets:Null<Array<Float>>;
}

typedef DeathData =
{
  /**
   * The amount to offset the camera by while focusing on this character as they die.
   * Default value focuses on the character's graphic midpoint.
   * @default [0, 0]
   */
  var ?cameraOffsets:Array<Float>;

  /**
   * The amount to zoom the camera by while focusing on this character as they die.
   * Value is a multiplier of the default camera zoom for the stage.
   * @default 1.0
   */
  var ?cameraZoom:Float;

  /**
   * Impose a delay between when the character reaches `0` health and when the death animation plays.
   * @default 0.0
   */
  var ?preTransitionDelay:Float;
}
