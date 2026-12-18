package funkin.modding.psych;

import flixel.FlxSprite;
import flixel.text.FlxText;

/**
 * Keeps the sprites, texts and sounds Lua scripts create, keyed by the tag they were given.
 *
 * Psych scripts address these by name (`setProperty('whiteBg.x', 100)`), so every object a script
 * makes has to be reachable by its tag. Psych itself keeps one GLOBAL table for every script, so
 * lookups fall back to {@link PsychLuaManager}'s cross-script registry after this script's own
 * entries - a song script can move a sprite the HUD script built. Ownership is remembered so a
 * closing script only unregisters what it created.
 */
@:nullSafety
class PsychLuaObjects
{
  /**
   * The script this store belongs to, used as the owner of global registry entries.
   */
  public var owner:Null<PsychLuaScript> = null;

  /**
   * Sprites and texts created through `makeLuaSprite`, `makeAnimatedLuaSprite`, `makeLuaText`, ...
   */
  public final sprites:Map<String, FlxSprite> = new Map<String, FlxSprite>();

  /**
   * Text objects created through `makeLuaText`.
   */
  public final texts:Map<String, FlxText> = new Map<String, FlxText>();

  /**
   * Whether a sprite is attached to the PlayState (`addLuaSprite`) rather than merely created.
   */
  public final onStage:Map<String, Bool> = new Map<String, Bool>();

  /**
   * Sounds created through `playSound`, keyed by tag.
   */
  public final sounds:Map<String, funkin.audio.FunkinSound> = new Map<String, funkin.audio.FunkinSound>();

  /**
   * Variables set through `setVar`, shared with other scripts of the same mod.
   */
  public final variables:Map<String, Dynamic> = new Map<String, Dynamic>();

  public function new()
  {
  }

  /**
   * Register a sprite under a tag.
   *
   * @param tag The name Lua will use.
   * @param sprite The sprite.
   */
  public function addSprite(tag:Null<String>, sprite:Null<FlxSprite>):Void
  {
    if (tag == null || sprite == null) return;
    sprites.set(tag, sprite);
    if (owner != null) PsychLuaManager.registerGlobalSprite(tag, sprite, owner);
  }

  /**
   * Look a sprite up by tag: this script's own entry first, then every other loaded script's,
   * exactly like Psych's shared variable table.
   *
   * @param tag The name Lua used.
   * @return The sprite, or `null` when no such tag exists.
   */
  public function getSprite(tag:Null<String>):Null<FlxSprite>
  {
    if (tag == null) return null;
    var local:Null<FlxSprite> = sprites.get(tag);
    if (local != null) return local;
    return PsychLuaManager.globalGetSprite(tag);
  }

  public function exists(tag:Null<String>):Bool
  {
    return tag != null && (sprites.exists(tag) || PsychLuaManager.globalSpriteExists(tag));
  }

  /**
   * Whether a sprite was created under this tag (by this or any other loaded script).
   */
  public function spriteExists(tag:Null<String>):Bool
  {
    return tag != null && (sprites.exists(tag) || PsychLuaManager.globalSpriteExists(tag));
  }

  /**
   * Whether a text object was created under this tag (by this or any other loaded script).
   */
  public function textExists(tag:Null<String>):Bool
  {
    return tag != null && (texts.exists(tag) || PsychLuaManager.globalTextExists(tag));
  }

  /**
   * Register a text object under a tag.
   */
  public function addText(tag:Null<String>, text:Null<FlxText>):Void
  {
    if (tag == null || text == null) return;
    texts.set(tag, text);
    if (owner != null) PsychLuaManager.registerGlobalText(tag, text, owner);
  }

  /**
   * Look a text object up by tag, falling back to other scripts' entries.
   */
  public function getText(tag:Null<String>):Null<FlxText>
  {
    if (tag == null) return null;
    var local:Null<FlxText> = texts.get(tag);
    if (local != null) return local;
    return PsychLuaManager.globalGetText(tag);
  }

  /**
   * Forget a text object.
   */
  public function removeText(tag:Null<String>):Void
  {
    if (tag == null) return;
    texts.remove(tag);
    onStage.remove(tag);
    if (owner != null) PsychLuaManager.unregisterGlobalText(tag, owner);
  }

  /**
   * Forget a sprite.
   */
  public function removeSprite(tag:Null<String>):Void
  {
    if (tag == null) return;
    sprites.remove(tag);
    onStage.remove(tag);
    if (owner != null) PsychLuaManager.unregisterGlobalSprite(tag, owner);
  }

  /**
   * Release everything this script created.
   */
  public function clear():Void
  {
    if (owner != null)
    {
      for (tag in sprites.keys())
        PsychLuaManager.unregisterGlobalSprite(tag, owner);
      for (tag in texts.keys())
        PsychLuaManager.unregisterGlobalText(tag, owner);
    }

    sprites.clear();
    texts.clear();
    onStage.clear();
    sounds.clear();
    variables.clear();
  }
}
