package funkin.play.character;

import funkin.modding.events.ScriptEvent;
import funkin.modding.PsychModHandler;
import funkin.util.assets.FlxAnimationUtil;
import flixel.graphics.frames.FlxFramesCollection;
import funkin.data.animation.AnimationData;
import funkin.data.character.CharacterData.CharacterRenderType;

/**
 * A SparrowCharacter is a Character which is rendered by
 * displaying an animation derived from a SparrowV2 atlas spritesheet file.
 *
 * BaseCharacter has game logic, SparrowCharacter has only rendering logic.
 * KEEP THEM SEPARATE!
 */
class SparrowCharacter extends BaseCharacter
{
  public function new(id:String)
  {
    super(id, CharacterRenderType.Sparrow);
  }

  override function onCreate(event:ScriptEvent):Void
  {
    // Display a custom scope for debugging purposes.
    #if FEATURE_DEBUG_TRACY
    cpp.vm.tracy.TracyProfiler.zoneScoped('SparrowCharacter.create(${this.characterId})');
    #end

    loadSpritesheet();
    loadAnimations();

    super.onCreate(event);
  }

  function loadSpritesheet()
  {
    trace('Loading assets for Sparrow character "${characterId}"', flixel.util.FlxColor.fromString("#89CFF0"));

    var psychKey:Null<String> = PsychModHandler.psychCharacterKeyFromId(characterId);
    var tex:Null<FlxFramesCollection> = psychKey == null
      ? Paths.getSparrowAtlas(_data.assetPath)
      : PsychModHandler.loadPsychCharacterAtlas(psychKey, _data.assetPath);

    // The mod's own arena/image can be missing even though its JSON exists (a mod may reuse the
    // base game's spritesheet but ship its own animations, offsets and icon). Psych keeps the
    // mod's JSON and only ever falls back to *the base game*, never to another mod. Going through
    // `Paths` here would search Polymod's merged pool, where a different mod that happens to ship
    // the same `characters/<name>` would silently win - the classic same-name character bleed.
    if (tex == null && psychKey != null)
    {
      tex = PsychModHandler.loadBaseCharacterAtlas(_data.assetPath);
      if (tex != null)
      {
        trace(' WARNING '.warning() + '[SparrowCharacter] "$psychKey" has no atlas in its mod; falling back to the base game "${_data.assetPath}".');
      }
    }

    if (tex == null)
    {
      trace('Could not load Sparrow sprite: ${_data.assetPath}');
      return;
    }

    this.frames = tex;

    if (_data.isPixel)
    {
      this.isPixel = true;
      this.antialiasing = false;
    }
    else
    {
      this.isPixel = false;
      this.antialiasing = true;
    }

    this.setScale(_data.scale);
  }

  function loadAnimations()
  {
    trace('[SPARROWCHAR] Loading ${_data.animations.length} animations for ${characterId}');

    for (anim in _data.animations)
    {
      addAnimation(anim);

      if (anim.offsets == null)
      {
        setAnimationOffsets(anim.name, 0, 0);
      }
      else
      {
        setAnimationOffsets(anim.name, anim.offsets[0], anim.offsets[1]);
      }
    }

    var animNames = this.animation.getNameList();
    trace('[SPARROWCHAR] Successfully loaded ${animNames.length} animations for ${characterId}');

    // "3 animations requested, 2 loaded" used to be the only clue that something was wrong,
    // and it was easy to miss: a missing `singUP` does not crash, the character just refuses to
    // move and every script that calls `playAnim` looks broken instead. Name them.
    if (animNames.length < _data.animations.length)
    {
      var missing:Array<String> = [];
      for (anim in _data.animations)
      {
        if (!this.animation.exists(anim.name)) missing.push('${anim.name} ("${anim.prefix}")');
      }
      trace(' WARNING '.warning() + '[SPARROWCHAR] ${characterId} is missing ${missing.length} animation(s): ${missing.join(", ")}');
    }
  }

  /**
   * Register one authored animation, recovering from the two ways a spritesheet can disagree
   * with the JSON that describes it.
   *
   * Psych mods export their JSON from the character editor, which happily stores a frame prefix
   * or an index list that the shipped atlas no longer matches after a re-export. Psych itself
   * would then simply have no such animation, so this is not compatibility drift - but a
   * silently animation-less character is impossible to diagnose from the outside, which is why
   * every step below is logged.
   *
   * @return Whether the animation ended up registered on this sprite.
   */
  function addAnimation(anim:AnimationData):Bool
  {
    var prefixes:Array<String> = [];
    if (anim.prefix != null && anim.prefix.length > 0)
    {
      prefixes.push(anim.prefix);

      // Second chance: the same name with different spacing/case (or a prefix that still
      // carries its frame numbers) is a very common hand-editing slip in `characters/*.json`.
      var lenient:Null<String> = FlxAnimationUtil.findPrefix(this, anim.prefix);
      if (lenient != null && lenient != anim.prefix) prefixes.push(lenient);
    }

    var hasIndices:Bool = anim.frameIndices != null && anim.frameIndices.length > 0;

    for (prefix in prefixes)
    {
      var exact:Bool = FlxAnimationUtil.addAtlasAnimation(this, {
        name: anim.name,
        prefix: prefix,
        offsets: anim.offsets,
        looped: anim.looped,
        flipX: anim.flipX,
        flipY: anim.flipY,
        frameRate: anim.frameRate,
        frameIndices: anim.frameIndices
      });
      if (exact) return true;

      if (hasIndices)
      {
        // The authored indices point past the end of this prefix run (a JSON re-exported
        // against a shorter spritesheet). Playing the whole run is not what the author drew,
        // but it keeps the character animating instead of freezing on one frame.
        var whole:Bool = FlxAnimationUtil.addAtlasAnimation(this, {
          name: anim.name,
          prefix: prefix,
          offsets: anim.offsets,
          looped: anim.looped,
          flipX: anim.flipX,
          flipY: anim.flipY,
          frameRate: anim.frameRate,
          frameIndices: null
        });
        if (whole)
        {
          trace(' WARNING '.warning()
            + '[SPARROWCHAR] "${anim.name}" asks for frames ${anim.frameIndices} but "$prefix" does not reach them; playing the whole run instead.');
          return true;
        }
      }
    }

    trace(' WARNING '.warning()
      + '[SPARROWCHAR] Could not build animation "${anim.name}" (prefix="${anim.prefix}", indices=${anim.frameIndices}) for ${characterId}; the atlas holds '
      + (this.frames == null ? 0 : this.frames.numFrames) + ' frame(s).');
    return false;
  }

  /**
   * Find the atlas' own spelling of a frame prefix, tolerating case, spaces, underscores and a
   * prefix that still has its trailing frame numbers attached.
   *
   * @param prefix The prefix declared by the JSON.
   * @return The prefix as it actually appears in the atlas, or `null` when nothing matches.
   */
  function findLenientPrefix(prefix:String):Null<String>
  {
    if (this.frames == null) return null;

    var target:String = normalizeFrameKey(prefix);
    if (target.length == 0) return null;

    var partial:Null<String> = null;
    for (frame in this.frames.frames)
    {
      if (frame.name == null) continue;

      var run:String = frameRunPrefix(frame.name);
      var key:String = normalizeFrameKey(run);
      if (key.length < 3) continue;

      if (key == target) return run;
      if (partial == null && StringTools.startsWith(key, target)) partial = run;
      if (partial == null && StringTools.startsWith(target, key)) partial = run;
    }

    return partial;
  }

  /**
   * The part of a frame name before its trailing frame number and extension
   * (`"Guard Walk0007.png"` -> `"Guard Walk"`).
   */
  static function frameRunPrefix(frameName:String):String
  {
    var end:Int = frameName.length;

    var dot:Int = frameName.lastIndexOf('.');
    if (dot > 0) end = dot;

    while (end > 0)
    {
      var code:Int = StringTools.fastCodeAt(frameName, end - 1);
      if (code < '0'.code || code > '9'.code) break;
      end--;
    }

    return frameName.substring(0, end);
  }

  /**
   * Lower-case a frame prefix and drop everything that is not a letter or a digit, so that
   * `"guard walk"`, `"Guard_Walk"` and `"guardwalk"` compare equal.
   */
  static function normalizeFrameKey(value:String):String
  {
    var out:StringBuf = new StringBuf();

    for (i in 0...value.length)
    {
      var code:Int = StringTools.fastCodeAt(value, i);
      if (code >= 'A'.code && code <= 'Z'.code) code += 32;

      var isDigit:Bool = code >= '0'.code && code <= '9'.code;
      var isLower:Bool = code >= 'a'.code && code <= 'z'.code;
      if (isDigit || isLower) out.addChar(code);
    }

    return out.toString();
  }
}
