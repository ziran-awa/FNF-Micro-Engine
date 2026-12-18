package modformat;

/**
 * Codename Engine character XML -> Psych character JSON, with **no engine dependencies**.
 *
 * Codename describes a character as `<char sprite="BOYFRIEND" icon="bf" ...>` plus one `<anim>`
 * per animation (`source-codename/codename/funkin/game/Character.hx`, `buildCharacter`), while
 * everything else in this codebase - the Psych loader, V-Slice's `CharacterData` - speaks the Psych
 * JSON shape. This module is the bridge.
 *
 * It stops at "a Dynamic that looks like `characters/<name>.json`": the actual translation into
 * `CharacterData` is `PsychModHandler.buildPsychCharacterData`, shared with real Psych characters
 * so both get identical atlas, icon and dancing behaviour.
 *
 * Kept dependency-free (only `Xml`) so `tools/verify_formats.hx` can run it through
 * `haxe --interp`.
 */
class CodenameCharacterXml
{
  /**
   * Turn a `<char>` document into the Psych character JSON structure.
   *
   * Attribute mapping:
   *
   * | Codename XML | Psych JSON | note |
   * |---|---|---|
   * | `sprite` | `image: "characters/<sprite>"` | Psych paths drop the `shared/` segment |
   * | `x` / `y` | `position: [x, y]` | |
   * | `camx` / `camy` | `camera_position: [x, y]` | |
   * | `icon` | `healthicon` | |
   * | `flipX` | `flip_x` | inverted for `isPlayer="true"`, see below |
   * | `scale` | `scale` | |
   * | `holdTime` | `sing_duration` | |
   * | `antialiasing="false"` | `no_antialiasing: true` | |
   * | `<anim name anim x y fps loop indices>` | `animations[]` | |
   *
   * @param root The `<char>` element.
   * @param characterName The character's file name, used for defaults and as the display name.
   * @return The Psych-shaped character JSON, or `null` when the document declares no animations.
   */
  public static function toPsychJson(root:Xml, characterName:String):Null<Dynamic>
  {
    if (root == null) return null;

    var sprite:String = attr(root, 'sprite', characterName);

    var animations:Array<Dynamic> = [];
    for (child in root.elements())
    {
      if (child.nodeName.toLowerCase() != 'anim') continue;

      var name:String = attr(child, 'name', '');
      if (name.length == 0) continue;

      // Codename calls the frame prefix `anim`; when it is missing the animation is named after
      // the prefix, which is what Psych charts and V-Slice both assume too.
      var prefix:String = attr(child, 'anim', name);

      var entry:Dynamic = {
        anim: name,
        name: prefix,
        fps: Std.int(num(child, 'fps', 24)),
        loop: attr(child, 'loop', 'false') == 'true',
        offsets: [num(child, 'x', 0), num(child, 'y', 0)]
      };

      var indices:Array<Int> = parseIndices(attr(child, 'indices', ''));
      if (indices.length > 0) Reflect.setField(entry, 'indices', indices);

      animations.push(entry);
    }

    if (animations.length == 0) return null;

    // Codename flips the sprite *again* for characters marked `isPlayer` (`Character.fixChar`),
    // so the authored `flipX` is the opposite of what the renderer needs for a player character.
    var flipX:Bool = attr(root, 'flipX', 'false') == 'true';
    if (attr(root, 'isPlayer', 'false') == 'true') flipX = !flipX;

    return {
      name: characterName,
      image: 'characters/$sprite',
      position: [num(root, 'x', 0), num(root, 'y', 0)],
      camera_position: [num(root, 'camx', 0), num(root, 'camy', 0)],
      scale: num(root, 'scale', 1),
      flip_x: flipX,
      healthicon: attr(root, 'icon', characterName),
      sing_duration: num(root, 'holdTime', 4),
      no_antialiasing: attr(root, 'antialiasing', 'true') == 'false',
      animations: animations
    };
  }

  /**
   * `"0,1,2"` / `"0..3"` into a frame index list.
   *
   * Both syntaxes appear in the wild: Codename's own `CoolUtil.parseNumberRange` handles `a..b`,
   * while hand-written files tend to use a plain comma separated list.
   */
  public static function parseIndices(value:String):Array<Int>
  {
    var result:Array<Int> = [];
    if (value == null || value.length == 0) return result;

    for (part in value.split(','))
    {
      var piece:String = StringTools.trim(part);
      if (piece.length == 0) continue;

      var range:Int = piece.indexOf('..');
      if (range > 0)
      {
        var from:Null<Int> = Std.parseInt(StringTools.trim(piece.substr(0, range)));
        var to:Null<Int> = Std.parseInt(StringTools.trim(piece.substr(range + 2)));
        if (from == null || to == null) continue;

        if (to < from)
        {
          var swap:Int = from;
          from = to;
          to = swap;
        }

        for (i in from...to + 1)
          result.push(i);
        continue;
      }

      var single:Null<Int> = Std.parseInt(piece);
      if (single != null) result.push(single);
    }

    return result;
  }

  static function attr(node:Xml, name:String, fallback:String):String
  {
    if (node == null) return fallback;

    var value:Null<String> = node.get(name);
    if (value == null || value.length == 0) return fallback;
    return StringTools.trim(value);
  }

  /**
   * Read a numeric attribute.
   *
   * `Xml.get()` answers an empty string for a missing attribute, so the empty case has to be
   * handled explicitly - otherwise a missing `x` would fall through `Std.parseFloat` and take the
   * default anyway, but a missing `fps` on a `0` fps animation would silently become 24.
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
