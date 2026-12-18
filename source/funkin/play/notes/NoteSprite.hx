package funkin.play.notes;

import funkin.data.song.SongData.SongNoteData;
import funkin.data.song.SongData.NoteParamData;
import funkin.play.notes.notestyle.NoteStyle;
import funkin.graphics.FunkinSprite;
import funkin.graphics.shaders.HSVShader;

class NoteSprite extends FunkinSprite
{
  static final DIRECTION_COLORS:Array<String> = ['purple', 'blue', 'green', 'red'];

  /**
   * The hold note sprite for this note.
   */
  public var holdNoteSprite:SustainTrail;

  var hsvShader:HSVShader;

  /**
   * The strum time at which the note should be hit, in milliseconds.
   */
  public var strumTime(get, set):Float;

  function get_strumTime():Float
  {
    return this.noteData?.time ?? 0.0;
  }

  function set_strumTime(value:Float):Float
  {
    if (this.noteData == null) return value;
    return this.noteData.time = value;
  }

  /**
   * The length for which the note should be held, in milliseconds.
   * Defaults to 0 for single notes.
   */
  public var length(get, set):Float;

  function get_length():Float
  {
    return this.noteData?.length ?? 0.0;
  }

  function set_length(value:Float):Float
  {
    if (this.noteData == null) return value;
    return this.noteData.length = value;
  }

  /**
   * An extra attribute for the note.
   * For example, whether the note is an "alt" note, or whether it has custom behavior on hit.
   */
  public var kind(get, set):Null<String>;

  function get_kind():Null<String>
  {
    return this.noteData?.kind;
  }

  function set_kind(value:String):String
  {
    if (this.noteData == null) return value;
    return this.noteData.kind = value;
  }

  /**
   * An array of custom parameters for this note
   */
  public var params(get, set):Array<NoteParamData>;

  function get_params():Array<NoteParamData>
  {
    return this.noteData?.params ?? [];
  }

  function set_params(value:Array<NoteParamData>):Array<NoteParamData>
  {
    if (this.noteData == null) return value;
    return this.noteData.params = value;
  }

  /**
   * Psych 兼容：`note.mustPress`（该音符是否玩家侧）。
   * V-Slice 用 strumline 归属表达左右，这里从 Psych 层的音符注册表回查。
   */
  public var mustPress(get, never):Bool;

  function get_mustPress():Bool
  {
    return funkin.modding.psych.PsychLuaManager.noteIsPlayer(this);
  }

  /**
   * Psych 兼容别名：Psych 的 `Note.playAnim(...)`。
   */
  public function playAnim(name:String, force:Bool = false, reversed:Bool = false, startFrame:Int = 0):Void
  {
    this.animation.play(name, force, reversed, startFrame);
  }

  /**
   * 上一次套用的 note style id。
   *
   * 音符是池化复用的：只要皮肤没换、图集也没被回收，就没必要重建帧和四组动画 ——
   * `NoteStyle.buildNoteSprite()` 里的 `addByPrefix` 每条都要把图集帧扫一遍，
   * 一帧里同时冒出七八颗音符时就是「箭头生成卡一下」的主要开销。
   */
  public var appliedNoteStyleId:Null<String> = null;

  /**
   * 当前的帧数据还能不能用。
   *
   * 图集可能被 `FlxG.bitmap.clearCache()`（切 State）回收掉，`frames.parent` 会是
   * 已销毁的 `FlxGraphic`。这种时候必须重建，不能走快路径。
   */
  public function hasUsableNoteFrames():Bool
  {
    @:nullSafety(Off)
    {
      if (frames == null) return false;
      if (frames.parent == null) return false;
      if (frames.parent.isDestroyed) return false;
    }

    return true;
  }

  /**
   * The data of the note (i.e. the direction.)
   */
  public var direction(default, set):NoteDirection;

  function set_direction(value:Int):Int
  {
    if (frames == null) return value;

    playNoteAnimation(value);

    this.direction = value;
    return this.direction;
  }

  /**
   * The note data associated with this note sprite.
   * This is used to store the strum time, length, and other properties.
   */
  public var noteData:SongNoteData;

  /**
   * Set this to `false` to disable scoring for this note.
   * The note will no longer count towards ratings, points, or accuracy.
   * @default `true` to enable scoring.
   */
  public var scoreable:Bool = true;

  /**
   * Psych's `Note.copyY`: when `false` the note's y stays frozen (battle-mode "stuck" notes in
   * Deltarune Show Time! write this every frame). Hit detection is time-based, so only the
   * visual position freezes.
   */
  public var copyY:Bool = true;

  /**
   * Psych's `Note.copyX`: when `false` the note's x stays frozen.
   */
  public var copyX:Bool = true;

  /**
   * Psych's `Note.copyAlpha` (source-p `objects/Note.hx:521`): while `true` the note copies its
   * receptor's alpha every frame.
   *
   * 这是「隐藏对手箭头」能成立的前提：脚本只写
   * `setPropertyFromGroup('opponentStrums', i, 'alpha', 0)`，Psych 原版靠
   * `daNote.alpha = strum.alpha * multAlpha` 让滚过来的音符一起消失。缺这一条就只剩
   * receptor 不见了，音符照样滚过去。
   */
  public var copyAlpha:Bool = true;

  /**
   * Psych's `Note.multAlpha`: multiplied into the copied receptor alpha.
   */
  public var multAlpha:Float = 1.0;

  /**
   * Whether this note is a hold note.
   * This is true if the length is greater than 0.
   */
  public var isHoldNote(get, never):Bool;

  function get_isHoldNote():Bool
  {
    return noteData.length > 0;
  }

  /**
   * The Y Offset of the note.
   */
  public var yOffset:Float = 0.0;

  /**
   * Psych's `Note.offsetX` (source-p `objects/Note.hx`): a horizontal nudge applied on top of the
   * strumline's positioning. Psych itself adjusts it for pixel-style note skins; mods also write
   * it directly (this project's `note size and position.lua` zeroes it every frame to clear
   * sustain-piece offsets). It must exist as a writable field, or the Lua layer's reflective write
   * fails with "Invalid field" and the script breaks.
   */
  public var offsetX:Float = 0.0;

  /**
   * Psych's `Note.offsetY`: like {@link offsetX} but vertical - Psych adds it into the per-frame
   * `y` calculation that derives the note's position from its strum time (see
   * `Strumline.updateNotes`, which mirrors that).
   */
  public var offsetY:Float = 0.0;

  /**
   * build 时算好的「原始绝对 x」（未受脚本搬动 receptor 影响的位置）。
   *
   * 每帧的定位是 `baseX + receptor 的位移量 + offsetX`（见 `Strumline.updateNotes`），
   * 与 Psych 的 `followStrumNote()` 同构：脚本把整列 receptor 搬到屏幕中间
   * （`setPropertyFromGroup('playerStrums', i, 'x', ...)`）时，音符跟着一起走。
   * 用偏移量而不是直接对齐 receptor.x，是因为 receptor.x 里含 INITIAL_OFFSET 与
   * noteStyle 的视觉偏移，直接当基准会让整列音符偏右约 28px。
   */
  public var baseX:Float = 0.0;

  /**
   * Set this flag to true when hitting the note to avoid scoring it multiple times.
   */
  public var hasBeenHit:Bool = false;

  /**
   * Register this note as hit only after any other notes
   */
  public var lowPriority:Bool = false;

  /**
   * This is true if the note is later than 10 frames within the strumline,
   * and thus can't be hit by the player.
   * It will be destroyed after it moves offscreen.
   * Managed by PlayState.
   */
  public var hasMissed:Bool;

  /**
   * This is true if the note is earlier than 10 frames within the strumline.
   * and thus can't be hit by the player.
   * Managed by PlayState.
   */
  public var tooEarly:Bool;

  /**
   * This is true if the note is within 10 frames of the strumline,
   * and thus may be hit by the player.
   * Managed by PlayState.
   */
  public var mayHit:Bool;

  /**
   * This is true if the PlayState has performed the logic for missing this note.
   * Subtracting score, subtracting health, etc.
   */
  public var handledMiss:Bool;

  public function new(noteStyle:NoteStyle, direction:Int = 0)
  {
    super(0, -9999);
    this.direction = direction;

    this.hsvShader = new HSVShader();

    this.alpha = 1;

    setupNoteGraphic(noteStyle);
  }

  /**
   * Creates frames and animations
   * @param noteStyle The `NoteStyle` instance
   */
  public function setupNoteGraphic(noteStyle:NoteStyle):Void
  {
    noteStyle.buildNoteSprite(this);

    // `false` disables the update() function for performance.
    this.active = noteStyle.isNoteAnimated();
  }

  /**
   * Retrieve the value of the param with the given name
   * @param name Name of the param
   * @return Null<Dynamic>
   */
  public function getParam(name:String):Null<Dynamic>
  {
    for (param in params)
    {
      if (param.name == name)
      {
        return param.value;
      }
    }
    return null;
  }

  #if FLX_DEBUG
  /**
   * Call this to override how debug bounding boxes are drawn for this sprite.
   */
  public override function drawDebugOnCamera(camera:flixel.FlxCamera):Void
  {
    if (!camera.visible || !camera.exists || !isOnScreen(camera)) return;

    var gfx = beginDrawDebug(camera);

    var rect = getBoundingBox(camera);
    trace('note sprite bounding box: ' + rect.x + ', ' + rect.y + ', ' + rect.width + ', ' + rect.height);

    gfx.lineStyle(2, 0xFFFF66FF, 0.5); // thickness, color, alpha
    gfx.drawRect(rect.x, rect.y, rect.width, rect.height);

    gfx.lineStyle(2, 0xFFFFFF66, 0.5); // thickness, color, alpha
    gfx.drawRect(rect.x, rect.y + rect.height / 2, rect.width, 1);

    endDrawDebug(camera);
  }
  #end

  function playNoteAnimation(value:Int):Void
  {
    animation.play(DIRECTION_COLORS[value] + 'Scroll');
  }

  public function desaturate():Void
  {
    this.hsvShader.saturation = 0.2;
    this.shader = this.hsvShader;
  }

  public function setHue(hue:Float):Void
  {
    this.hsvShader.hue = hue;
    if (hue != 1.0) this.shader = this.hsvShader;
  }

  public override function revive():Void
  {
    super.revive();
    this.visible = true;
    this.alpha = 1.0;
    this.active = false;
    this.tooEarly = false;
    this.hasBeenHit = false;
    this.mayHit = false;
    this.hasMissed = false;
    this.handledMiss = false;
    this.holdNoteSprite = null;

    // The hsvShader should only be applied when it's necessary.
    // Otherwise, it should be turned off to keep note batching.
    this.shader = null;
    this.hsvShader.hue = 1.0;
    this.hsvShader.saturation = 1.0;
    this.hsvShader.value = 1.0;
  }

  public override function kill():Void
  {
    super.kill();
  }

  public override function destroy():Void
  {
    // This function should ONLY get called as you leave PlayState entirely.
    // Otherwise, we want the game to keep reusing note sprites to save memory.
    super.destroy();
  }
}
