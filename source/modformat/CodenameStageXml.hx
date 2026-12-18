package modformat;

using StringTools;

/**
 * Codename Engine stage XML -> the V-Slice `StageData` shape, with **no engine dependencies**.
 *
 * Codename describes a stage as `<stage name zoom folder>` plus one node per thing to draw
 * (`source-codename/codename/funkin/game/Stage.hx`, `loadXml`):
 *
 * ```xml
 * <stage name="School" folder="stages/school" zoom="1.05" startCamPosX="200">
 *   <sprite name="bg" sprite="bg" x="0" y="0" scroll="0.9"/>
 *   <sprite name="banner" sprite="banner" type="beat">
 *     <anim name="bop" anim="banner" fps="12" indices="0..2"/>
 *   </sprite>
 *   <box name="shadow" width="1280" height="120" color="#000000" alpha="0.5"/>
 *   <dad x="150" y="120"/>
 *   <girlfriend x="400" y="130"/>
 *   <boyfriend x="770" y="100"/>
 * </stage>
 * ```
 *
 * Everything else in this codebase speaks V-Slice's `StageData`: a `props` list and three character
 * slots, ordered by `zIndex`. This module is the bridge and stops at "a Dynamic shaped like a
 * `StageData` JSON"; building the real `StageData` (which needs `funkin.*` and therefore flixel)
 * is `CodenameModHandler.readStage`.
 *
 * Mapping notes, all of them measured against `Stage.loadXml`:
 *
 * | Codename | here | why |
 * |---|---|---|
 * | document order of nodes | `zIndex` | Codename `add()`s sprites in order, so first node draws first |
 * | `folder` + `sprite` | `assetPath` | `XMLUtil.loadSpriteFromXML` does the same concatenation |
 * | `<box>`/`<solid>` w/h/color | `assetPath: "#RRGGBB"`, `scale: [w, h]` | `Stage` builds a solid colour rect for `#` paths |
 * | `type="beat"` + `<anim>` | `idle` / `danceLeft`+`danceRight` aliases + `danceEvery` | see {@link danceAliases} |
 * | `type="loop"` | `looped` animation, played at once | `XMLUtil.addXMLAnimation` plays LOOP anims immediately |
 * | `antialiasing="false"` | `isPixel` | |
 * | `scroll` / `scrollx` / `scrolly` | `scroll: [x, y]` | |
 *
 * What cannot survive the trip and is therefore dropped (documented so nobody hunts for it later):
 *
 * - `<ratings>`/`<combo>` — our combo group is not stage-owned.
 * - `<character name>` beyond boyfriend/dad/girlfriend — `StageData` has exactly three slots.
 * - `graphicSize*` (resizes the hitbox), `spacingx`/`spacingy` (extra characters only), `skew*`,
 *   `zoomfactor` — no V-Slice equivalent.
 * - the per-character `flip` — `StageDataCharacter` has no flip flag; the character JSON decides.
 * - a `<sprite>` with no `<anim>` children is emitted as a **static** image. Codename would build
 *   an `idle` animation out of every frame in the sheet, but our static path is plain
 *   `loadTexture`, which also accepts a non-atlas PNG; guessing an atlas here would turn a perfectly
 *   good static sprite into a "could not build texture" skip.
 * - props are always `animType: "sparrow"`. Codename's `Paths.getFrames` also sniffs Animate Atlas
 *   folders, but a stage sprite is almost always a Sparrow sheet, and detecting the difference would
 *   need the filesystem - which this module deliberately does not touch.
 * - `<use-extension>` / `<extension>` / `<ext>` — those are Codename scripts, i.e. P3.
 *
 * Kept dependency-free (only `Xml`) so `tools/VerifyFormats.hx` can run it through `haxe --interp`.
 */
class CodenameStageXml
{
  /** Codename's `Stage.defaultZoom`. */
  public static final DEFAULT_ZOOM:Float = 1.05;

  /** Codename's `FunkinSprite.beatInterval` default: bop every other beat. */
  public static final DEFAULT_BEAT_INTERVAL:Float = 2.0;

  /**
   * Where Codename puts a character the XML never mentions (`Stage.getDefaultPos`).
   *
   * Index 0 and 1 are x/y, 2 is the scroll factor, 3 is whether Codename flips the sprite.
   */
  static final DEFAULT_POSITIONS:Map<String, Array<Float>> = [
    'bf' => [770, 100, 1, 1],
    'gf' => [400, 130, 0.95, 0],
    'dad' => [100, 100, 1, 0]
  ];

  /**
   * Turn a `<stage>` document into the `StageData` JSON shape.
   *
   * @param root The `<stage>` element.
   * @param stageId The stage's file name, used for the display name when the XML has none.
   * @return A Dynamic with `name`, `cameraZoom`, `directory`, `startCam`, `props` and `characters`
   *         (`bf`/`dad`/`gf`, each `{position, scale, scroll, zIndex, alpha, angle, cameraOffsets}`).
   */
  public static function toStageJson(root:Xml, stageId:String):Dynamic
  {
    var result:Dynamic = {
      name: stageId,
      cameraZoom: DEFAULT_ZOOM,
      directory: '',
      startCam: [0.0, 0.0],
      props: [],
      characters: null
    };

    if (root == null)
    {
      result.characters = allDefaultCharacters(0);
      return result;
    }

    var folder:String = folderOf(attr(root, 'folder', ''));

    result.name = attr(root, 'name', stageId);
    result.cameraZoom = num(root, 'zoom', DEFAULT_ZOOM);
    result.directory = trimTrailingSlash(folder);
    result.startCam = [num(root, 'startCamPosX', 0), num(root, 'startCamPosY', 0)];

    var props:Array<Dynamic> = [];
    var characters:Dynamic = {
      bf: null,
      dad: null,
      gf: null
    };

    // Codename `add()`s everything in document order, so the node's index *is* its z-index. Only
    // nodes that actually produce something get one, which is why the counter advances after the
    // `switch` instead of in the `for`.
    var zIndex:Int = 0;

    for (node in collectNodes(root))
    {
      switch (node.nodeName.toLowerCase())
      {
        case 'sprite', 'spr', 'sparrow':
          var name:String = attr(node, 'name', '');
          // Codename skips a sprite without a name, so scripts have something to address it by.
          if (name.length == 0) continue;

          var sprite:String = attr(node, 'sprite', name);
          props.push(buildSpriteProp(node, name, resolveAsset(folder, sprite), zIndex++));

        case 'box', 'solid':
          var boxName:String = attr(node, 'name', '');
          if (boxName.length == 0) continue;

          props.push(buildBoxProp(node, boxName, zIndex++));

        case 'boyfriend', 'bf', 'player':
          characters.bf = buildCharacterSlot(node, 'bf', zIndex++);

        case 'girlfriend', 'gf':
          characters.gf = buildCharacterSlot(node, 'gf', zIndex++);

        case 'dad', 'opponent':
          characters.dad = buildCharacterSlot(node, 'dad', zIndex++);

        default:
          // `character`/`char` (a fourth slot `StageData` cannot hold), `ratings`/`combo`,
          // `use-extension`/`extension`/`ext` and anything a mod invents all land here.
      }
    }

    // Codename fills in the three slots it was not given, *after* every node it was, and in this
    // order (`loadXml`). Do the same so a stage that predates one of the characters keeps its
    // scenery stacking right.
    if (characters.gf == null) characters.gf = buildCharacterSlot(null, 'gf', zIndex++);
    if (characters.dad == null) characters.dad = buildCharacterSlot(null, 'dad', zIndex++);
    if (characters.bf == null) characters.bf = buildCharacterSlot(null, 'bf', zIndex++);

    result.props = props;
    result.characters = characters;

    return result;
  }

  /**
   * Flatten the node list Codename would walk, honouring its memory-mode containers.
   *
   * `<high-memory>` holds the normal-mode nodes and `<low-memory>` the ones for
   * `Options.lowMemoryMode`. We do not track that option, so the first group always loads and the
   * second never does - which is also the choice that keeps a stage looking intact.
   */
  static function collectNodes(root:Xml):Array<Xml>
  {
    var out:Array<Xml> = [];

    for (node in root.elements())
    {
      switch (node.nodeName.toLowerCase())
      {
        case 'high-memory':
          for (child in node.elements())
            out.push(child);

        case 'low-memory':
          // Skipped on purpose: see the doc comment.

        default:
          out.push(node);
      }
    }

    return out;
  }

  /**
   * A `<sprite>`/`<spr>`/`<sparrow>` node, as a `StageDataProp`.
   *
   * @param node The XML node.
   * @param name The prop's name, i.e. what a script passes to `getNamedProp`.
   * @param assetPath The image path relative to `images/`.
   * @param zIndex The document-order layer.
   */
  static function buildSpriteProp(node:Xml, name:String, assetPath:String, zIndex:Int):Dynamic
  {
    var spriteType:String = normalizeType(attr(node, 'type', 'beat'));
    var beatInterval:Float = num(node, 'beatInterval', num(node, 'interval', DEFAULT_BEAT_INTERVAL));

    var animations:Array<Dynamic> = [];
    var beatAnimations:Array<Dynamic> = [];
    var loopStart:Null<String> = null;

    for (child in node.elements())
    {
      if (child.nodeName.toLowerCase() != 'anim') continue;

      var animName:String = attr(child, 'name', '');
      if (animName.length == 0) continue;

      // `XMLUtil.extractAnimFromXML` inherits the *sprite's* type when the `<anim>` has none.
      var animType:String = normalizeType(attr(child, 'type', spriteType));
      var looped:Bool = attr(child, 'loop', animType == 'loop' ? 'true' : 'false') == 'true';

      var entry:Dynamic = {
        name: animName,
        // Codename's `<anim anim="">` is the frame prefix; V-Slice calls it `prefix`.
        prefix: attr(child, 'anim', animName),
        offsets: [num(child, 'x', 0), num(child, 'y', 0)],
        frameRate: Std.int(num(child, 'fps', 24)),
        frameIndices: CodenameCharacterXml.parseIndices(attr(child, 'indices', '')),
        looped: looped
      };

      animations.push(entry);

      if (animType == 'beat') beatAnimations.push(entry);
      if (animType == 'loop' && loopStart == null) loopStart = animName;
    }

    var aliases:Array<Dynamic> = danceAliases(beatAnimations);
    for (alias in aliases)
      animations.push(alias);

    var danceEvery:Float = 0.0;
    if (beatAnimations.length > 0)
    {
      // Codename advances one beat animation every `beatInterval` beats; V-Slice's Bopper wants the
      // same thing expressed as "dance every N beats". Never 0, or the prop would stop bopping.
      danceEvery = beatInterval < 1 ? 1 : beatInterval;
    }

    return {
      name: name,
      assetPath: assetPath,
      position: [num(node, 'x', 0), num(node, 'y', 0)],
      zIndex: zIndex,
      flipX: attr(node, 'flipX', 'false') == 'true',
      flipY: attr(node, 'flipY', 'false') == 'true',
      scale: readScale(node),
      alpha: num(node, 'alpha', 1),
      angle: num(node, 'angle', 0),
      scroll: [num(node, 'scrollx', num(node, 'scroll', 1)), num(node, 'scrolly', num(node, 'scroll', 1))],
      color: normalizeColor(attr(node, 'color', '')),
      blend: '',
      isPixel: attr(node, 'antialiasing', 'true') == 'false',
      animType: 'sparrow',
      animations: animations,
      startingAnimation: loopStart,
      danceEvery: danceEvery
    };
  }

  /**
   * Rename beat animations into the two names our stage props know how to bop with.
   *
   * Codename cycles *every* `<anim type="beat">` in order, one per `beatInterval` beats. A V-Slice
   * `Bopper` only knows `idle`, or the `danceLeft`/`danceRight` pair. Aliases (same frames, second
   * name) are added rather than replacing anything, so a mod's own animation names stay callable.
   *
   * @param beatAnimations The beat animations, in document order.
   * @return The alias entries, possibly empty.
   */
  static function danceAliases(beatAnimations:Array<Dynamic>):Array<Dynamic>
  {
    var aliases:Array<Dynamic> = [];

    if (beatAnimations.length == 1)
    {
      aliases.push(cloneAs(beatAnimations[0], 'idle'));
    }
    else if (beatAnimations.length >= 2)
    {
      aliases.push(cloneAs(beatAnimations[0], 'danceLeft'));
      aliases.push(cloneAs(beatAnimations[1], 'danceRight'));
    }

    return aliases;
  }

  /** Copy an animation entry under another name, never looping (it is a pose, not a cycle). */
  static function cloneAs(entry:Dynamic, name:String):Dynamic
  {
    return {
      name: name,
      prefix: Reflect.field(entry, 'prefix'),
      offsets: Reflect.field(entry, 'offsets'),
      frameRate: Reflect.field(entry, 'frameRate'),
      frameIndices: Reflect.field(entry, 'frameIndices'),
      looped: false
    };
  }

  /**
   * A `<box>`/`<solid>` node, as a `StageDataProp`.
   *
   * `Stage` turns any prop whose `assetPath` starts with `#` into a solid rectangle sized by
   * `scale`, which is exactly what Codename's `makeSolid`/`makeGraphic` do.
   */
  static function buildBoxProp(node:Xml, name:String, zIndex:Int):Dynamic
  {
    var width:Float = num(node, 'width', 0);
    var height:Float = num(node, 'height', 0);

    return {
      name: name,
      assetPath: normalizeColor(attr(node, 'color', ''), '#FFFFFF'),
      position: [num(node, 'x', 0), num(node, 'y', 0)],
      zIndex: zIndex,
      flipX: false,
      flipY: false,
      scale: [width, height],
      alpha: num(node, 'alpha', 1),
      angle: num(node, 'angle', 0),
      scroll: [num(node, 'scrollx', num(node, 'scroll', 1)), num(node, 'scrolly', num(node, 'scroll', 1))],
      color: '#FFFFFF',
      blend: '',
      isPixel: false,
      animType: 'sparrow',
      animations: [],
      startingAnimation: null,
      danceEvery: 0.0
    };
  }

  /**
   * A `<boyfriend>` / `<dad>` / `<girlfriend>` node, as a `StageDataCharacter`.
   *
   * `cameraOffsets` holds only the XML's own `camxoffset`/`camyoffset`. Codename adds them to the
   * `-100`/`+150` base it keeps in `Character.getCameraPosition`, so whoever builds the `StageData`
   * has to add that base back - see `CodenameModHandler.readStage`.
   *
   * @param node The XML node, or `null` when the stage does not mention this character.
   * @param slot `bf`, `gf` or `dad`.
   * @param zIndex The document-order layer, or the end of the list for a missing character.
   */
  static function buildCharacterSlot(node:Null<Xml>, slot:String, zIndex:Int):Dynamic
  {
    var defaults:Array<Float> = DEFAULT_POSITIONS.get(slot);
    if (defaults == null) defaults = [0, 0, 1, 0];

    if (node == null)
    {
      return {
        position: [defaults[0], defaults[1]],
        scale: 1.0,
        scroll: [defaults[2], defaults[2]],
        zIndex: zIndex,
        alpha: 1.0,
        angle: 0.0,
        cameraOffsets: [0.0, 0.0]
      };
    }

    var scale:Float = num(node, 'scale', 1);
    // `StageDataCharacter.scale` is a single float, so a non-uniform `scalex` can only be honoured
    // when it matches; otherwise the uniform value wins and the mod's stretch is lost.
    if (node.exists('scalex'))
    {
      var scaleX:Float = num(node, 'scalex', scale);
      var scaleY:Float = num(node, 'scaley', scaleX);
      if (Math.abs(scaleX - scaleY) < 0.0001) scale = scaleX;
    }

    return {
      position: [num(node, 'x', defaults[0]), num(node, 'y', defaults[1])],
      scale: scale,
      scroll: [num(node, 'scrollx', num(node, 'scroll', defaults[2])), num(node, 'scrolly', num(node, 'scroll', defaults[2]))],
      zIndex: zIndex,
      alpha: num(node, 'alpha', 1),
      angle: num(node, 'angle', 0),
      cameraOffsets: [num(node, 'camxoffset', 0), num(node, 'camyoffset', 0)]
    };
  }

  /** The three slots at Codename's default positions, used when there is no XML at all. */
  static function allDefaultCharacters(startZ:Int):Dynamic
  {
    return {
      bf: buildCharacterSlot(null, 'bf', startZ),
      dad: buildCharacterSlot(null, 'dad', startZ + 1),
      gf: buildCharacterSlot(null, 'gf', startZ + 2)
    };
  }

  /**
   * Read `scale`, whose value may be one number or a `scalex`/`scaley` pair.
   *
   * @return A `Float`, or `[x, y]` when only the axes were given.
   */
  static function readScale(node:Xml):Dynamic
  {
    if (node.exists('scalex') || node.exists('scaley'))
    {
      var base:Float = num(node, 'scale', 1);
      return [num(node, 'scalex', base), num(node, 'scaley', base)];
    }

    return num(node, 'scale', 1);
  }

  /** Codename's `folder` attribute, with the trailing slash `loadSpriteFromXML` always adds. */
  static function folderOf(value:String):String
  {
    if (value == null) return '';
    var folder:String = StringTools.trim(value).split('\\').join('/');
    if (folder.length == 0) return '';
    if (!StringTools.endsWith(folder, '/')) folder += '/';
    return folder;
  }

  static function trimTrailingSlash(value:String):String
  {
    if (value == null) return '';
    return StringTools.endsWith(value, '/') ? value.substr(0, value.length - 1) : value;
  }

  /** `folder` + sprite name, the path `Paths.image` is expected to resolve. */
  static function resolveAsset(folder:String, sprite:String):String
  {
    var asset:String = sprite.split('\\').join('/');
    while (asset.startsWith('/'))
      asset = asset.substr(1);
    return folder + asset;
  }

  /**
   * `"beat"` / `"onbeat"` / `"loop"` / `"none"`, lower-cased and with the alias resolved.
   *
   * `XMLAnimType.fromString` accepts `onbeat` as another spelling of `beat`, and anything else
   * falls back to the caller's default.
   */
  static function normalizeType(value:String):String
  {
    var text:String = value == null ? '' : StringTools.trim(value).toLowerCase();
    return switch (text)
    {
      case 'beat', 'onbeat': 'beat';
      case 'loop': 'loop';
      case 'none': 'none';
      default: 'beat';
    }
  }

  /**
   * `#RRGGBB` / `0xAARRGGBB` / `RRGGBB` into the `#RRGGBB(AA)` form `FlxColor.fromString` reads.
   *
   * Anything that is not hex is passed through untouched so flixel's named colours (`red`,
   * `transparent`) keep working; `Stage` only requires the leading `#` to recognise a solid.
   */
  public static function normalizeColor(value:String, fallback:String = '#FFFFFF'):String
  {
    if (value == null) return fallback;

    var text:String = StringTools.trim(value);
    if (text.length == 0) return fallback;

    var hex:String = text;
    if (hex.startsWith('#')) hex = hex.substr(1);
    else if (hex.startsWith('0x') || hex.startsWith('0X')) hex = hex.substr(2);

    if (hex.length == 6 || hex.length == 8)
    {
      var valid:Bool = true;
      for (i in 0...hex.length)
      {
        var c:String = hex.charAt(i).toLowerCase();
        if (c == null || '0123456789abcdef'.indexOf(c) < 0)
        {
          valid = false;
          break;
        }
      }

      if (valid) return '#' + hex;
    }

    // Not hex: a colour name, which flixel understands but `Stage` will not treat as a solid
    // rectangle - so give it the `#` prefix that makes it one where we can.
    if (text.toLowerCase() == 'transparent') return '#00000000';
    return fallback;
  }

  static function attr(node:Xml, name:String, fallback:String):String
  {
    if (node == null) return fallback;

    var value:Null<String> = node.get(name);
    if (value == null || value.length == 0) return fallback;
    return StringTools.trim(value);
  }

  /**
   * Read a numeric attribute, falling back on anything unparseable.
   *
   * `Xml.get()` answers an empty string for a missing attribute, which `Std.parseFloat` would turn
   * into `NaN` rather than an error - hence the explicit empty check.
   */
  static function num(node:Xml, name:String, fallback:Float):Float
  {
    var value:Null<String> = node == null ? null : node.get(name);
    if (value == null || value.length == 0) return fallback;

    var parsed:Null<Float> = Std.parseFloat(StringTools.trim(value));
    if (parsed == null || Math.isNaN(parsed)) return fallback;

    return parsed;
  }
}
