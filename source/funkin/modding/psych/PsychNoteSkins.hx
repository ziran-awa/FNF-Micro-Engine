package funkin.modding.psych;

import flixel.FlxG;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.frames.FlxFrame;
import flixel.math.FlxRect;
import funkin.play.PlayState;
import funkin.play.notes.NoteSprite;
import funkin.play.notes.Strumline;
import funkin.play.notes.StrumlineNote;
import funkin.play.notes.SustainTrail;
import funkin.play.notes.notestyle.NoteStyle;
import openfl.display.BitmapData;
import openfl.geom.Point;
import openfl.geom.Rectangle;
import openfl.utils.AssetType;
import openfl.utils.Assets;

/**
 * Psych's per-note texture system.
 *
 * A Psych script re-skins arrows and note heads with
 * `setPropertyFromGroup('playerStrums', i, 'texture', 'noteSkins/NOTE_assets')` (and the same on
 * `unspawnNotes` / `notes`), which Psych turns into `note.texture = ...` + `reloadNote()`. The
 * atlases use Psych's fixed Sparrow names - receptors `arrowLEFT` / `left press` / `left confirm`,
 * note heads `purple0` / `blue0` / `green0` / `red0` - which have nothing to do with the V-Slice
 * note style prefixes (`staticLeft0`, `noteLeft`, ...), so the animations have to be re-added by
 * name with Psych's prefixes.
 *
 * Pixel skins (Psych's `pixelUI/...` sheets, no Sparrow XML) are supported too: they are sliced
 * as fixed grids exactly like `StrumNote.reloadNote` / `Note.loadPixelNoteAnims` do - 4x5 for
 * receptors and heads, 4x2 for the `...ENDS` hold sheet.
 *
 * Hold tails render through V-Slice's `SustainTrail`, which maps an 8-column hold asset; Psych
 * atlases instead ship `<color> hold piece` / `<color> hold end` Sparrow frames, so the tail
 * graphic is synthesized at runtime into V-Slice's layout.
 */
@:nullSafety
class PsychNoteSkins
{
  /** Psych's `StrumNote` column order: left, down, up, right. */
  static final STRUM_CAPS:Array<String> = ['LEFT', 'DOWN', 'UP', 'RIGHT'];

  /** FNF/Psych note colors, indexed by lane. */
  static final NOTE_COLORS:Array<String> = ['purple', 'blue', 'green', 'red'];

  /** Native cell size of FNF's Sparrow `NOTE_assets` - what the 0.7 note scales normalize to. */
  static final SPARROW_CELL:Int = 150;

  /** Synthesized hold-tail strips, one per Psych texture path. */
  static var holdStripCache:Map<String, FlxGraphic> = [];

  /**
   * Parsed Sparrow atlases, one per Psych texture path.
   *
   * `resolveAtlas()` 的调用点非常密：初始化时两条 strumline × 4 个 receptor 各一次，
   * 之后**每生成一颗音符**（`applyToNote`）又各一次。每次都是完整的 XML 解析 +
   * 重建 `FlxAtlasFrames`，在长谱面里就是持续性的卡顿。图集本身是只读的，
   * 同一路径解析一次共享给所有 sprite 即可。
   *
   * 和 `holdStripCache` 一样，purge 之后 `parent` 已 `destroy()`，读出前必须校验。
   */
  static var atlasCache:Map<String, FlxAtlasFrames> = [];

  /**
   * Whether a cached graphic is still safe to hand to a sprite.
   *
   * `FunkinMemory.purgeUnreferencedTextures()` runs on every state switch and calls
   * `graphic.destroy()` on anything that is not `persist`. `destroy()` nulls `bitmap` and
   * `shader`, but this Map still holds the (now hollow) `FlxGraphic`. Passing that to
   * `loadGraphic()` makes its `frames` setter assign `null` to the sprite's own `graphic`,
   * and `SustainTrail.applyCustomHoldGraphic()` then dereferences `graphic.width` and crashes.
   * So every cache read must validate, and every cache write must be purge-proof.
   */
  static function isGraphicUsable(graphic:Null<FlxGraphic>):Bool
  {
    return graphic != null && graphic.bitmap != null && !graphic.isDestroyed;
  }

  /** Fetch a live cached graphic; evict entries a memory purge already destroyed. */
  static function getCachedGraphic(cacheKey:String):Null<FlxGraphic>
  {
    final cached:Null<FlxGraphic> = holdStripCache.get(cacheKey);
    if (cached == null) return null;
    if (!isGraphicUsable(cached))
    {
      holdStripCache.remove(cacheKey);
      return null;
    }
    return cached;
  }

  /**
   * Register a synthesized strip in both flixel's bitmap cache and ours.
   *
   * `persist` is essential: without it the next state switch destroys the graphic while this
   * Map keeps the reference. These strips are tiny (one per note skin), so keeping them alive
   * for the session is intentional. A destroyed graphic may still be registered under the same
   * flixel key, in which case `FlxG.bitmap.add()` would hand it straight back - drop it first.
   */
  static function cacheStrip(cacheKey:String, bitmap:BitmapData):Null<FlxGraphic>
  {
    final stale:Null<FlxGraphic> = FlxG.bitmap.get(cacheKey);
    if (stale != null && !isGraphicUsable(stale)) FlxG.bitmap.removeByKey(cacheKey);

    final graphic:Null<FlxGraphic> = FlxG.bitmap.add(bitmap, false, cacheKey);
    if (graphic == null) return null;
    graphic.persist = true;
    holdStripCache[cacheKey] = graphic;
    return graphic;
  }

  /**
   * Normalize a Psych texture path (with or without `images/`, with or without an extension) to
   * the asset key `Paths` lookups use.
   */
  static function normalizeTexturePath(texturePath:Null<String>):String
  {
    if (texturePath == null || texturePath.length == 0) return '';

    var path:String = texturePath.split('\\').join('/');
    while (path.startsWith('./'))
    {
      path = path.substr(2);
    }
    if (path.startsWith('images/')) path = path.substr('images/'.length);

    var lower:String = path.toLowerCase();
    for (extension in ['.png', '.jpg', '.jpeg', '.gif', '.webp'])
    {
      if (lower.endsWith(extension))
      {
        path = path.substr(0, path.length - extension.length);
        break;
      }
    }
    return path;
  }

  /**
   * Resolve a Psych texture path to a Sparrow atlas. Mod files resolve through the same `Paths`
   * lookups every other Lua image uses.
   *
   * 结果按路径缓存：`resolveAtlas()` 在音符生成热路径上（每个音符都会走到），
   * 不缓存的话每颗音符都要重新解析一次 XML。
   */
  public static function resolveAtlas(texturePath:Null<String>):Null<FlxAtlasFrames>
  {
    var path:String = normalizeTexturePath(texturePath);
    if (path.length == 0) return null;

    final cached:Null<FlxAtlasFrames> = atlasCache.get(path);
    if (cached != null)
    {
      if (isGraphicUsable(cached.parent)) return cached;
      // purge 已经把贴图销毁了，这份 atlas 共享给在飞的音符会变成空帧，丢掉重解析。
      atlasCache.remove(path);
    }

    try
    {
      if (!Assets.exists(funkin.Paths.file('images/$path.xml'), AssetType.TEXT)) return null;

      final atlas:Null<FlxAtlasFrames> = funkin.Paths.getSparrowAtlas(path);
      if (atlas != null) atlasCache[path] = atlas;
      return atlas;
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  /** The atlas region of the first Sparrow frame whose name starts with `frameName`. */
  static function frameRegion(atlas:FlxAtlasFrames, frameName:String):Null<FlxRect>
  {
    for (frame in atlas.frames)
    {
      // Sparrow keeps the packed index suffix on every name ('purple hold piece0000'), so match
      // by prefix the same way addByPrefix does; an exact-name compare never matches.
      if (frame.name != null && frame.name.startsWith(frameName))
      {
        // Rotated frames cannot be copied region-by-region; Sparrow atlases rarely use them.
        return frame.angle == FlxFrameAngle.ANGLE_0 ? frame.frame : null;
      }
    }
    return null;
  }

  /**
   * Build (or fetch from cache) the 8-column hold strip a Psych note skin needs for V-Slice's
   * `SustainTrail`.
   *
   * V-Slice maps its hold asset as `[hold piece, end cap]` column pairs left to right (see
   * `SustainTrail.updateClipping`), while Psych atlases store `<color> hold piece` and
   * `<color> hold end` frames per color. This composes the Psych frames into V-Slice's layout.
   *
   * @return The strip graphic, or `null` when the atlas has no usable hold frames - the running
   *         note style's own tails stay in that case.
   */
  public static function resolveHoldStrip(texturePath:String):Null<FlxGraphic>
  {
    var cacheKey:String = normalizeTexturePath(texturePath);
    if (cacheKey.length == 0) return null;

    final cached:Null<FlxGraphic> = getCachedGraphic('psych:holdstrip:$cacheKey');
    if (cached != null) return cached;

    var atlas:Null<FlxAtlasFrames> = resolveAtlas(texturePath);
    if (atlas == null || atlas.parent == null || atlas.parent.bitmap == null) return null;

    var regions:Array<FlxRect> = [];
    var cellWidth:Int = 0;
    var cellHeight:Int = 0;
    for (color in NOTE_COLORS)
    {
      for (suffix in [' hold piece', ' hold end'])
      {
        var region:Null<FlxRect> = frameRegion(atlas, '$color$suffix');
        if (region == null) return null;
        cellWidth = Std.int(Math.max(cellWidth, Math.ceil(region.width)));
        cellHeight = Std.int(Math.max(cellHeight, Math.ceil(region.height)));
        regions.push(region);
      }
    }

    var strip:BitmapData = new BitmapData(cellWidth * 8, cellHeight, true, 0);
    for (column in 0...regions.length)
    {
      var region:FlxRect = regions[column];
      strip.copyPixels(atlas.parent.bitmap, new Rectangle(region.x, region.y, region.width, region.height), new Point(column * cellWidth, 0));
    }

    return cacheStrip('psych:holdstrip:$cacheKey', strip);
  }

  /**
   * Resolve a Psych pixel skin: a plain PNG with no Sparrow XML, sliced on a fixed grid.
   *
   * Psych resolves these as `pixelUI/<texture>` on pixel stages; mods may pass either the bare
   * name or the `pixelUI/`-prefixed path, so both locations are tried.
   *
   * @param texturePath The Psych texture path.
   * @param suffix An extra suffix before `.png` (e.g. `ENDS` for the hold sheet).
   * @param cacheKeySuffix Differentiates cached graphics per suffix.
   * @return The cached grid graphic, or `null` when no PNG exists at either location.
   */
  public static function resolvePixelGraphic(texturePath:String, suffix:String, cacheKeySuffix:String):Null<FlxGraphic>
  {
    var path:String = normalizeTexturePath(texturePath);
    if (path.length == 0) return null;

    var cacheKey:String = 'psych:pixel:$cacheKeySuffix:$path$suffix';
    final cached:Null<FlxGraphic> = getCachedGraphic(cacheKey);
    if (cached != null) return cached;

    var candidates:Array<String> = ['$path$suffix'];
    if (path.startsWith('pixelUI/'))
    {
      // Bare path already carries the prefix; also try it stripped for assets stored unprefixed.
      candidates.push(path.substr('pixelUI/'.length) + suffix);
    }
    else
    {
      candidates.push('pixelUI/$path$suffix');
    }

    try
    {
      for (candidate in candidates)
      {
        var file:String = funkin.Paths.file('images/$candidate.png');
        if (!Assets.exists(file, AssetType.BINARY)) continue;

        var bitmap:BitmapData = Assets.getBitmapData(file);
        if (bitmap == null) continue;

        return cacheStrip(cacheKey, bitmap);
      }
    }
    catch (e:Dynamic)
    {
      return null;
    }
    return null;
  }

  /**
   * Slice a pixel grid graphic into atlas frames by hand (one `FlxFrame` per cell, named
   * `grid0...`), since `FlxTileFrames` produces a non-`FlxAtlasFrames` collection sprites cannot
   * take as `frames`.
   */
  static function pixelGridFrames(graphic:FlxGraphic, columns:Int, rows:Int):Null<FlxAtlasFrames>
  {
    if (graphic == null || graphic.width < columns || graphic.height < rows) return null;
    var cellWidth:Float = Math.floor(graphic.width / columns);
    var cellHeight:Float = Math.floor(graphic.height / rows);
    if (cellWidth < 1 || cellHeight < 1) return null;

    var framesObj:FlxAtlasFrames = new FlxAtlasFrames(graphic);
    for (index in 0...(columns * rows))
    {
      // The angle argument stays on its default (ANGLE_0); flixel 6's FlxFrame constructor takes
      // the parent *graphic* and fills in `type`, `sourceSize` and `offset` itself.
      var frame:FlxFrame = new FlxFrame(graphic);
      frame.name = 'grid$index';
      frame.frame = FlxRect.get((index % columns) * cellWidth, Std.int(index / columns) * cellHeight, cellWidth, cellHeight);
      frame.sourceSize.set(cellWidth, cellHeight);
      frame.offset.set(0, 0);
      framesObj.pushFrame(frame);
    }
    return framesObj;
  }

  /**
   * The scale which makes a pixel cell render at the same display size as FNF's Sparrow cell
   * does under the note style's own scale, keeping V-Slice's strumline/note layout intact.
   * (Psych multiplies the raw cell by `daPixelZoom` instead, which assumes its own 30px cells;
   * mods ship pixel sheets of varying cell sizes, so normalizing is the layout-safe choice.)
   */
  static function pixelCellScale(graphic:FlxGraphic, columns:Float, styleScale:Float):Float
  {
    var cellWidth:Float = Math.max(1, graphic.width / columns);
    return styleScale * SPARROW_CELL / cellWidth;
  }

  /**
   * Re-skin one receptor with a Psych note-skin atlas (`StrumNote.reloadNote` equivalent).
   *
   * @param target The strumline receptor.
   * @param texturePath The Psych texture path, e.g. `noteSkins/NOTE_assets`.
   * @param noteStyle The running song's note style, for the scale (Psych's `noteSize` default
   *        matches V-Slice's `0.7`).
   * @return `true` when the atlas resolved and was applied.
   */
  public static function applyToStrum(target:StrumlineNote, texturePath:String, noteStyle:Null<NoteStyle>):Bool
  {
    var atlas:Null<FlxAtlasFrames> = resolveAtlas(texturePath);
    if (atlas == null) return applyToStrumPixel(target, texturePath, noteStyle);

    // Psych's `StrumNote.reloadNote` replays whatever animation was running across the reload
    // (`playAnim(lastAnim, true)`) - a receptor keeps confirming while a script re-skins it.
    var lastAnim:Null<String> = target.animation.curAnim?.name;

    var lane:Int = target.direction % 4;
    var cap:String = STRUM_CAPS[lane];

    // 图集缺关键帧就整个拒绝：换上去后 `static` 动画不存在，receptor 会停在上一套图集已失效的
    // 帧上，看起来就是"箭头不见了"。名字不标准的图集（不是 NOTE_assets 的 `arrowLEFT`/
    // `left press`/`left confirm` 约定）保持默认皮肤，并把图集里实际有的帧名打出来方便定位。
    if (frameRegion(atlas, 'arrow$cap') == null)
    {
      trace(' WARNING '.warning()
        + '[PsychNoteSkins] Skin "$texturePath" has no "arrow$cap" receptor frame; keeping the default skin. Frames: '
        + describeAtlasFrames(atlas));
      return false;
    }

    // flixel scales around the origin (center), so the *display* center is `x + width/2`
    // regardless of scale. Psych's `StrumNote.reloadNote` never touches x/y though - mods position
    // strums themselves (their scripts write absolute x/y with top-left semantics), so moving x
    // here would corrupt the mod's own layout. Match Psych exactly: swap the atlas, set the
    // 0.7 scale, update the hitbox, leave x/y alone.
    target.frames = atlas;
    // Names match what StrumlineNote plays; prefixes match Psych's NOTE_assets. V-Slice plays
    // `press` on key down (StrumlineNote.playPress), while Psych's own name is `pressed` - register
    // both so neither the engine's call nor a script's playAnim misses after a re-skin.
    target.animation.addByPrefix('static', 'arrow$cap', 24, false);
    target.animation.addByPrefix('press', '${cap.toLowerCase()} press', 24, false);
    target.animation.addByPrefix('pressed', '${cap.toLowerCase()} press', 24, false);
    target.animation.addByPrefix('confirm', '${cap.toLowerCase()} confirm', 24, false);
    // The looped variant StrumlineNote can request while a note is held.
    if (!target.animation.exists('confirm-hold'))
    {
      target.animation.addByPrefix('confirm-hold', '${cap.toLowerCase()} confirm', 24, true);
    }
    // Psych's reloadNote also registers the four color names (green=arrowUP, blue=arrowDOWN,
    // purple=arrowLEFT, red=arrowRIGHT); some scripts playAnim a receptor by color.
    target.animation.addByPrefix('purple', 'arrowLEFT', 24, false);
    target.animation.addByPrefix('blue', 'arrowDOWN', 24, false);
    target.animation.addByPrefix('green', 'arrowUP', 24, false);
    target.animation.addByPrefix('red', 'arrowRIGHT', 24, false);

    var scale:Float = noteStyle?.getStrumlineScale() ?? 0.7;
    target.scale.set(scale, scale);
    target.updateHitbox();
    // Psych's `StrumNote.playAnim` runs `centerOffsets` + `centerOrigin` on every animation
    // change, so the trimmed frames' Sparrow offsets are normalized there; do the same once here
    // (StrumlineNote's own anim calls are V-Slice ones and never center).
    target.centerOffsets();
    target.centerOrigin();
    if (lastAnim != null && target.animation.exists(lastAnim))
    {
      target.animation.play(lastAnim, true);
      target.centerOffsets();
      target.centerOrigin();
    }
    else
    {
      target.playStatic();
    }

    // Psych only shows note splashes and hold covers when the skin ships their frames
    // (`PlayState` precache), and NOTE_assets-style atlases don't, so Psych pops neither. V-Slice
    // would still draw its own default-style splash and hold cover under the re-skinned arrows -
    // the one flag on the strumline gates both.
    var line:Null<Strumline> = target.isPlayer ? PlayState.instance?.playerStrumline : PlayState.instance?.opponentStrumline;
    if (line != null) line.showNotesplash = false;
    return true;
  }

  /**
   * The pixel branch of `StrumNote.reloadNote`: a 4x5 `pixelUI/...` sheet sliced by index with
   * antialiasing off, and Psych's exact frame indices - pressed `[4+lane, 8+lane]` at 12fps,
   * confirm `[12+lane, 16+lane]` at 24fps (12fps for the up receptor, per Psych's switch).
   */
  public static function applyToStrumPixel(target:StrumlineNote, texturePath:String, noteStyle:Null<NoteStyle>):Bool
  {
    var graphic:Null<FlxGraphic> = resolvePixelGraphic(texturePath, '', '');
    if (graphic == null) return false;

    var frames:Null<FlxAtlasFrames> = pixelGridFrames(graphic, 4, 5);
    if (frames == null) return false;

    var lane:Int = target.direction % 4;
    var lastAnim:Null<String> = target.animation.curAnim?.name;

    target.frames = frames;
    target.antialiasing = false;

    target.animation.add('static', [lane], 0, false);
    target.animation.add('pressed', [4 + lane, 8 + lane], 12, false);
    target.animation.add('confirm', [12 + lane, 16 + lane], lane == 2 ? 12 : 24, false);
    // V-Slice aliases, same names the Sparrow path registers.
    target.animation.add('press', [4 + lane, 8 + lane], 12, false);
    target.animation.add('confirm-hold', [12 + lane, 16 + lane], lane == 2 ? 12 : 24, true);

    var scale:Float = pixelCellScale(graphic, 4, noteStyle?.getStrumlineScale() ?? 0.7);
    target.scale.set(scale, scale);
    target.updateHitbox();
    target.centerOffsets();
    target.centerOrigin();

    if (lastAnim != null && target.animation.exists(lastAnim))
    {
      target.animation.play(lastAnim, true);
      target.centerOffsets();
      target.centerOrigin();
    }
    else
    {
      target.playStatic();
    }

    var line:Null<Strumline> = target.isPlayer ? PlayState.instance?.playerStrumline : PlayState.instance?.opponentStrumline;
    if (line != null) line.showNotesplash = false;
    return true;
  }

  /**
   * Re-skin one note head with a Psych note-skin atlas (`Note.reloadNote` head part), keeping the
   * hold tail (if the note has one) in the same skin.
   *
   * @param target The note sprite.
   * @param texturePath The Psych texture path.
   * @param noteStyle The running song's note style, for the scale.
   * @return `true` when the atlas resolved and was applied.
   */
  public static function applyToNote(target:NoteSprite, texturePath:String, noteStyle:Null<NoteStyle>):Bool
  {
    var atlas:Null<FlxAtlasFrames> = resolveAtlas(texturePath);
    if (atlas == null) return applyToNotePixel(target, texturePath, noteStyle);

    // Same guard as the receptor: this note's lane must have a head frame, or the re-skinned head
    // freezes on a frame the new atlas does not own and the note becomes invisible.
    var ownColor:String = NOTE_COLORS[target.direction % 4];
    if (frameRegion(atlas, '$ownColor' + '0') == null)
    {
      trace(' WARNING '.warning()
        + '[PsychNoteSkins] Skin "$texturePath" has no "$ownColor"0 note-head frame; keeping the default skin. Frames: '
        + describeAtlasFrames(atlas));
      return false;
    }

    // Psych's `Note.reloadNote` keeps x/y untouched across a re-skin (mods reposition notes via
    // their own scripts); moving x here would fight that. Same for the head's centering - Psych
    // runs `centerOffsets` + `centerOrigin` for non-sustain notes, so mirror it.
    target.frames = atlas;
    target.antialiasing = true;

    for (lane in 0...4)
    {
      var color:String = NOTE_COLORS[lane];
      // NoteSprite plays `<color>Scroll` when the lane's note is on screen; the atlas frame is
      // `purple0000`, so the prefix is `purple0` (FNF/Psych convention, no space). Register the
      // name WITHOUT the space - `NoteSprite.playNoteAnimation` plays `purpleScroll`, and a
      // space-bearing `purple Scroll` never matches, leaving a re-skinned head frozen on the
      // atlas's first frame (a receptor graphic) instead of its colored note head.
      target.animation.addByPrefix('${color}Scroll', '$color' + '0', 24, false);
      // Psych's own Lua-visible name, for scripts that `playAnim` a note directly.
      target.animation.addByPrefix('$color Scroll', '$color' + '0', 24, false);
    }

    var scale:Float = noteStyle?.getNoteScale() ?? 0.7;
    target.scale.set(scale, scale);
    target.updateHitbox();
    // Psych: `if(!isSustainNote) { centerOffsets(); centerOrigin(); }` after loadNoteAnims.
    target.centerOffsets();
    target.centerOrigin();

    // The frames swap underneath whatever animation was running when a script re-skins an
    // already-spawned note (`updateNotes` in Show Time!'s hud.lua); re-select this lane's scroll
    // animation so the head does not keep pointing at the previous atlas's frames.
    var lane:Int = target.direction;
    if (lane >= 0 && lane < NOTE_COLORS.length)
    {
      target.animation.play('${NOTE_COLORS[lane]}Scroll', true);
    }

    // V-Slice draws hold tails through SustainTrail with the note style's own hold asset; Psych's
    // note skins ship their own hold pieces, so swap the tail in the same pass. Tails stay the
    // style's own when the atlas has no hold frames.
    if (target.holdNoteSprite != null)
    {
      applyToHoldNote(target.holdNoteSprite, texturePath);
    }
    return true;
  }

  /**
   * The pixel branch of `Note.reloadNote` heads: a 4x5 `pixelUI/...` sheet where the heads sit in
   * the second row (`[noteData + 4]`, per `Note.loadPixelNoteAnims`), antialiasing off.
   */
  public static function applyToNotePixel(target:NoteSprite, texturePath:String, noteStyle:Null<NoteStyle>):Bool
  {
    var graphic:Null<FlxGraphic> = resolvePixelGraphic(texturePath, '', '');
    if (graphic == null) return false;

    var frames:Null<FlxAtlasFrames> = pixelGridFrames(graphic, 4, 5);
    if (frames == null) return false;

    var lane:Int = target.direction % 4;

    target.frames = frames;
    target.antialiasing = false;

    for (i in 0...4)
    {
      var color:String = NOTE_COLORS[i];
      // V-Slice's engine plays `<color>Scroll`; the space-bearing name is Psych's Lua-visible one.
      target.animation.add('${color}Scroll', [4 + i], 24, false);
      target.animation.add('$color Scroll', [4 + i], 24, false);
    }

    var scale:Float = pixelCellScale(graphic, 4, noteStyle?.getNoteScale() ?? 0.7);
    target.scale.set(scale, scale);
    target.updateHitbox();
    target.centerOffsets();
    target.centerOrigin();

    target.animation.play('${NOTE_COLORS[lane]}Scroll', true);

    if (target.holdNoteSprite != null)
    {
      applyToHoldNotePixel(target.holdNoteSprite, texturePath);
    }
    return true;
  }

  /**
   * Pixel hold tails: Psych composes them from the `pixelUI/<skin>ENDS` sheet - a 4x2 grid, top
   * row hold pieces, bottom row end caps - cut by index per `Note.loadPixelNoteAnims`
   * (`hold` = `[noteData]`, `holdend` = `[noteData + 4]`). Synthesized into V-Slice's 8-column
   * `[hold piece, end cap]` pair layout like the Sparrow path does.
   */
  public static function applyToHoldNotePixel(target:SustainTrail, texturePath:String):Bool
  {
    var ends:Null<FlxGraphic> = resolvePixelGraphic(texturePath, 'ENDS', 'ends');
    if (ends == null) return false;
    final endsGraphic:FlxGraphic = ends;
    if (endsGraphic.bitmap == null || endsGraphic.isDestroyed) return false;
    if (endsGraphic.width < 4 || endsGraphic.height < 2) return false;

    var cellWidth:Int = Std.int(endsGraphic.width / 4);
    var cellHeight:Int = Std.int(endsGraphic.height / 2);
    var cacheKey:String = 'psych:holdstrip-pixel:$texturePath';

    var strip:Null<FlxGraphic> = getCachedGraphic(cacheKey);
    if (strip == null)
    {
      var stripBitmap:BitmapData = new BitmapData(cellWidth * 8, cellHeight, true, 0);
      for (column in 0...4)
      {
        stripBitmap.copyPixels(endsGraphic.bitmap, new Rectangle(column * cellWidth, 0, cellWidth, cellHeight), new Point(column * 2 * cellWidth, 0));
        stripBitmap.copyPixels(endsGraphic.bitmap, new Rectangle(column * cellWidth, cellHeight, cellWidth, cellHeight), new Point((column * 2 + 1) * cellWidth, 0));
      }
      strip = cacheStrip(cacheKey, stripBitmap);
    }
    if (strip == null) return false;
    final stripGraphic:FlxGraphic = strip;
    if (!isGraphicUsable(stripGraphic)) return false;

    // No x compensation needed: Strumline re-derives the tail's x from the lane center every
    // frame (`-= width / 2`), so a swapped-in tail graphic of any width stays lane-centered.
    target.applyCustomHoldGraphic(stripGraphic);
    return true;
  }

  /**
   * Re-skin one hold tail with a Psych note-skin atlas (the hold piece / end cap part of Psych's
   * `Note.reloadNote`). The tail keeps its own scale, which `SustainTrail` derives from the
   * running note style.
   *
   * @return `true` when the hold frames resolved and were applied.
   */
  public static function applyToHoldNote(target:SustainTrail, texturePath:String):Bool
  {
    var strip:Null<FlxGraphic> = resolveHoldStrip(texturePath);
    if (strip == null) return false;
    final stripGraphic:FlxGraphic = strip;
    if (!isGraphicUsable(stripGraphic)) return false;

    // No x compensation needed: Strumline re-derives the tail's x from the lane center every
    // frame (`-= width / 2`), so a swapped-in tail graphic of any width stays lane-centered.
    target.applyCustomHoldGraphic(stripGraphic);
    return true;
  }

  /**
   * The first few frame names of an atlas, for the "why did this skin not apply" warning.
   */
  static function describeAtlasFrames(atlas:FlxAtlasFrames):String
  {
    var names:Array<String> = [];
    for (frame in atlas.frames)
    {
      if (frame.name != null && !names.contains(frame.name)) names.push(frame.name);
      if (names.length >= 8) break;
    }
    return names.length > 0 ? names.join(', ') : '(none)';
  }
}
