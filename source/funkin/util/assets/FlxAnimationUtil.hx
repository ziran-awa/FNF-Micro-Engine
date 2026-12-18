package funkin.util.assets;

import flixel.FlxSprite;
import funkin.graphics.FunkinSprite;
import flixel.graphics.frames.FlxFramesCollection;
import funkin.data.animation.AnimationData;

@:nullSafety
class FlxAnimationUtil
{
  /**
   * Properly adds an animation to a sprite based on the provided animation data.
   *
   * Flixel's `addByPrefix` / `addByIndices` report a bad prefix (or a frame index that the
   * prefix run does not reach) only through a log warning on *some* builds, so a caller could
   * not tell "the animation is there" from "the animation was silently skipped". The return
   * value makes that decidable: `true` only when the animation really exists afterwards.
   *
   * @return Whether the animation ended up registered on the sprite.
   */
  public static function addAtlasAnimation(target:FlxSprite, anim:AnimationData):Bool
  {
    if (anim.prefix == null) return false;

    var frameRate:Int = anim.frameRate ?? 24;
    var looped:Bool = anim.looped ?? false;
    var flipX:Bool = anim.flipX ?? false;
    var flipY:Bool = anim.flipY ?? false;

    if (anim.frameIndices != null && anim.frameIndices.length > 0)
    {
      target.animation.addByIndices(anim.name, anim.prefix, anim.frameIndices, '', frameRate, looped, flipX, flipY);
    }
    else
    {
      target.animation.addByPrefix(anim.name, anim.prefix, frameRate, looped, flipX, flipY);
    }

    return target.animation.exists(anim.name);
  }

  /**
   * Properly adds an animation to a texture atlas sprite based on the provided animation data.
   */
  public static function addTextureAtlasAnimation(target:FunkinSprite, anim:AnimationData):Void
  {
    if (!target.isAnimate) return;
    if (anim.prefix == null) return;

    var frameRate:Int = anim.frameRate ?? 24;
    var looped:Bool = anim.looped ?? false;
    var flipX:Bool = anim.flipX ?? false;
    var flipY:Bool = anim.flipY ?? false;
    var animType:String = anim.animType ?? "framelabel";

    if (anim.frameIndices != null && anim.frameIndices.length > 0)
    {
      switch (animType)
      {
        case "framelabel":
          target.anim.addByFrameLabelIndices(anim.name, anim.prefix, anim.frameIndices, frameRate, looped, flipX, flipY);
        case "symbol":
          target.anim.addBySymbolIndices(anim.name, anim.prefix, anim.frameIndices, frameRate, looped, flipX, flipY);
      }
    }
    else
    {
      switch (animType)
      {
        case "framelabel":
          target.anim.addByFrameLabel(anim.name, anim.prefix, frameRate, looped, flipX, flipY);
        case "symbol":
          target.anim.addBySymbol(anim.name, anim.prefix, frameRate, looped, flipX, flipY);
      }
    }
  }

  /**
   * Properly adds multiple animations to a sprite based on the provided animation data.
   */
  public static function addAtlasAnimations(target:FlxSprite, animations:Array<AnimationData>):Void
  {
    for (anim in animations)
    {
      addAtlasAnimation(target, anim);
    }
  }

  /**
   * Properly adds multiple animations to a texture atlas sprite based on the provided animation data.
   */
  public static function addTextureAtlasAnimations(target:FunkinSprite, animations:Array<AnimationData>):Void
  {
    for (anim in animations)
    {
      addTextureAtlasAnimation(target, anim);
    }
  }

  /**
   * Find the atlas' own spelling of a frame prefix.
   *
   * Psych mods export their animation data from the character editor, and hand-edited JSON
   * routinely drifts from the shipped spritesheet: `guard walk` vs `Guard_Walk`, or a prefix that
   * still carries its trailing frame numbers (`walk0000`). Flixel then finds zero frames and
   * silently registers nothing, which reads from the outside as "the character has no idle".
   *
   * @param target The sprite whose frames to search.
   * @param prefix The prefix declared by the data or the script.
   * @return The prefix as it actually appears in the atlas, or `null` when nothing is close.
   */
  public static function findPrefix(target:FlxSprite, prefix:String):Null<String>
  {
    if (prefix == null || prefix.length == 0) return null;

    var collection:Null<FlxFramesCollection> = target.frames;
    if (collection == null) return null;

    var wanted:String = normalizeFrameKey(prefix);
    if (wanted.length == 0) return null;

    var partial:Null<String> = null;
    for (frame in collection.frames)
    {
      if (frame.name == null) continue;

      var run:String = frameRunPrefix(frame.name);
      var key:String = normalizeFrameKey(run);
      if (key.length < 3) continue;

      if (key == wanted) return run;
      if (partial == null && StringTools.startsWith(key, wanted)) partial = run;
      if (partial == null && StringTools.startsWith(wanted, key)) partial = run;
    }

    return partial;
  }

  /**
   * Count how many frames in a sprite's atlas start with the given prefix.
   *
   * @param target The sprite whose frames to search.
   * @param prefix The prefix to count.
   * @return The number of matching frames, `0` when the sprite has no frames at all.
   */
  public static function countFramesWithPrefix(target:FlxSprite, prefix:String):Int
  {
    if (prefix == null || prefix.length == 0) return 0;

    var collection:Null<FlxFramesCollection> = target.frames;
    if (collection == null) return 0;

    var count:Int = 0;
    for (frame in collection.frames)
    {
      if (frame.name != null && frame.name.startsWith(prefix)) count++;
    }
    return count;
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

  /**
   * Combine two FlxFramesCollection objects into one.
   * @param a The first FlxFramesCollection
   * @param b The second FlxFramesCollection
   * @return FlxFramesCollection The combined FlxFramesCollection
   */
  public static function combineFramesCollections(a:FlxFramesCollection, b:FlxFramesCollection):FlxFramesCollection
  {
    @:nullSafety(Off)
    var result:FlxFramesCollection = new FlxFramesCollection(null, ATLAS, null);

    for (frame in a.frames)
    {
      result.pushFrame(frame);
    }
    for (frame in b.frames)
    {
      result.pushFrame(frame);
    }

    return result;
  }
}
