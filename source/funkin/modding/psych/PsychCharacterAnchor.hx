package funkin.modding.psych;

import funkin.play.character.BaseCharacter;

/**
 * Stand-in for the sprite group Psych Engine keeps a character in.
 *
 * Psych moves a character by moving the group around it - `setProperty('dadGroup.x', 200)`,
 * `doTweenX('id', 'dadGroup', 600, 0.25)` - and that position is the anchor the character's own
 * `position` from its JSON is measured from, not the sprite. V-Slice keeps no such group: the
 * character is a plain member of the stage and its `x` is already the corner of the sprite, so
 * writing a group position straight onto the character jumps it by the character's own offset.
 * Those offsets are large in the mods that use this - `Akage Reimagined` gives Teto's forms
 * positions like `[-1410, -170]` - so the difference is over a thousand pixels.
 *
 * This stands in for the group instead: it subtracts the character's offset when read, and adds it
 * back when written, so the anchor behaves the way the script expects. `x` and `y` are accessor
 * properties rather than plain fields because that is what `Reflect` and `FlxTween` reach on this
 * target, exactly as they do on an `FlxSprite`.
 */
class PsychCharacterAnchor
{
  /**
   * The character this group holds.
   */
  /**
   * The character this group holds. Public so `resolveSprite()` can answer
   * `getObjectOrder('boyfriendGroup')` with the character itself.
   */
  public final character:BaseCharacter;

  public function new(character:BaseCharacter)
  {
    this.character = character;
  }

  /**
   * The horizontal position of the group, in world coordinates.
   */
  public var x(get, set):Float;

  function get_x():Float
  {
    return character.x - slotOffsetX();
  }

  function set_x(value:Float):Float
  {
    character.x = value + slotOffsetX();
    return value;
  }

  /**
   * The vertical position of the group, in world coordinates.
   */
  public var y(get, set):Float;

  function get_y():Float
  {
    return character.y - slotOffsetY();
  }

  function set_y(value:Float):Float
  {
    character.y = value + slotOffsetY();
    return value;
  }

  /**
   * How far the character sits from the slot it was placed at, the way `Stage.applyCharacterSlot`
   * placed it.
   *
   * Both schemas end up putting the slot position in the character's `x` minus this much: Psych
   * adds the character's own `position`, plus half a frame's worth of its scale (flixel scales a
   * sprite around the centre of its frame and Psych does not compensate for it), and V-Slice
   * measures from the feet instead.
   */
  function slotOffsetX():Float
  {
    if (character.psychPositioning) return character.globalOffsets[0] + character.origin.x * (1 - character.scale.x);
    return character.globalOffsets[0] - character.characterOrigin.x;
  }

  function slotOffsetY():Float
  {
    if (character.psychPositioning) return character.globalOffsets[1] + character.origin.y * (1 - character.scale.y);
    return character.globalOffsets[1] - character.characterOrigin.y;
  }

  /**
   * Psych scripts layer props with `setObjectOrder(tag, getObjectOrder('boyfriendGroup') + 1)`.
   *
   * The group sits one slot *below* the character it holds: Psych's `boyfriendGroup` is the
   * container, so a sprite written at the group's index draws behind the character, and the `+ 1`
   * is the slot in front of him. Keeping that convention here lets a stage's back roots, front
   * roots and masks sandwich the cast instead of swallowing it.
   */
  public var zIndex(get, set):Int;

  function get_zIndex():Int
  {
    return character.zIndex - 1;
  }

  function set_zIndex(value:Int):Int
  {
    character.zIndex = value;
    return value;
  }
}
