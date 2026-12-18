package funkin.play.notes;

import flixel.util.FlxSignal.FlxTypedSignal;
import flixel.FlxG;
import funkin.play.notes.NoteVibrationsHandler.NoteStatus;
import funkin.play.notes.notestyle.NoteStyle;
import flixel.group.FlxSpriteGroup;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxSort;
import funkin.graphics.FunkinSprite;
import funkin.Preferences;
import funkin.data.song.SongData.SongNoteData;
import funkin.util.SortUtil;
import funkin.util.GRhythmUtil;
import funkin.play.notes.notekind.NoteKind;
import funkin.play.notes.notekind.NoteKindManager;
import flixel.math.FlxPoint;
#if mobile
import funkin.mobile.input.ControlsHandler;
import funkin.mobile.ui.FunkinHitbox.FunkinHitboxControlSchemes;
#end

/**
 * A group of sprites which handles the receptor, the note splashes, and the notes (with sustains) for a given player.
 */
class Strumline extends FlxSpriteGroup
{
  /**
   * The directions of the notes on the strumline, in order.
   */
  public static final DIRECTIONS:Array<NoteDirection> = [NoteDirection.LEFT, NoteDirection.DOWN, NoteDirection.UP, NoteDirection.RIGHT];

  /**
   * A magic number for the size of the strumline, in pixels.
   */
  public static final STRUMLINE_SIZE:Int = 104;

  /**
   * The spacing between notes on the strumline, in pixels.
   */
  public static final NOTE_SPACING:Int = STRUMLINE_SIZE + 8;

  // Positional fixes for new strumline graphics.
  static final INITIAL_OFFSET:Float = -0.275 * STRUMLINE_SIZE;
  static final NUDGE:Float = 2.0;

  public static final KEY_COUNT:Int = 4;
  static final NOTE_SPLASH_CAP:Int = 6;

  /**
   * `applyNoteData()` 时预建的音符精灵数量（每个 strumline 各一批）。
   *
   * 池空时 `constructNoteSprite()` 会在**开歌之后**（音符开始滚动的那一刻）临时 `new`，
   * 一次冒出好几颗就是掉帧点。预先建好一批并 `kill()` 掉，`getFirstAvailable()` 直接复用。
   * 24 覆盖得住绝大多数曲目的同屏音符数，不够时仍会按需扩。
   */
  static inline final PREWARM_NOTE_COUNT:Int = 24;

  /**
   * 音符逻辑（`updateNotes()`：位置重算 / 长条裁剪 / 长条状态机）的节流上限。
   * 「无限制帧率」下 update 每帧都跑，这里是 CPU 开销封顶的关键；240Hz 的粒度
   * 在任何实际滚动速度下都低于肉眼可分辨的步长，且有帧率上限时永远不会触发。
   */
  public static inline final NOTES_LOGIC_MIN_INTERVAL:Float = 1 / 240;

  /// 节流累加器，初值 ≥ 间隔保证第一次 update 就执行。
  var notesLogicAccumulator:Float = NOTES_LOGIC_MIN_INTERVAL;

  /** 上一次 `updateNotes()` 用的歌曲时间（毫秒）。时间没变就整段跳过，见 `update()`。 */
  var lastNotesLogicPosition:Float = -1;

  var renderDistanceMs(get, never):Float;

  /**
   * The custom render distance for the strumline.
   * This should be in miliseconds only! Not pixels.
   */
  public var customRenderDistanceMs:Float = 0.0;

  /**
   * Whether to use the custom render distance.
   * If false, the render distance will be calculated based on the screen height.
   */
  public var useCustomRenderDistance:Bool = false;

  function get_renderDistanceMs():Float
  {
    if (useCustomRenderDistance) return customRenderDistanceMs;
    // Only divide by lower scroll speeds to fix renderDistance being too short.
    // Dividing by higher scroll speeds breaks the input system by hitting later notes first!
    return FlxG.height / Constants.PIXELS_PER_MS / (scrollSpeed < 1 ? scrollSpeed : 1);
  }

  /**
   * Whether to play note splashes or not
   * TODO: Make this a setting!
   * IE: Settings.noSplash
   */
  public var showNotesplash:Bool = true;

  /**
   * Psych compatibility: Psych's `strumsBlocked` array gates key input per strum; scripts
   * (Show Time!'s `blockInput`) flip it during battle sections so the player cannot mash.
   * V-Slice has no per-strum gate, so the compatibility layer maps it onto this flag.
   */
  public var psychInputBlocked:Bool = false;

  /**
   * Whether this strumline is controlled by the player's inputs.
   * False means it's controlled by the opponent or Bot Play.
   */
  public var isPlayer:Bool;

  /**
   * Usually you want to keep this as is, but if you are using a Strumline and
   * playing a sound that has it's own conductor, set this (LatencyState for example)
   */
  public var conductorInUse(get, set):Conductor;

  // Used in-game to control the scroll speed within a song
  public var scrollSpeed:Float = 1.0;

  /**
   * Reset the scroll speed to the current chart's scroll speed.
   *
   * 最后再乘上玩家在 Freeplay「歌曲设置」里给**这首歌**调的倍率
   * （`Preferences.getSongScrollSpeed()`）。乘在这里而不是调用点上，是因为构造、换难度、
   * Psych 事件的重置都会走这个方法，漏一个地方就等于设置失效。传进来的 `newScrollSpeed`
   * 必须还是谱面原值，否则会叠乘。
   */
  public function resetScrollSpeed(?newScrollSpeed:Float):Void
  {
    final base:Float = newScrollSpeed ?? PlayState.instance?.currentChart?.scrollSpeed ?? 1.0;
    scrollSpeed = base * currentSongScrollMultiplier();
  }

  /**
   * 当前这一局对应歌曲的滚动速度倍率。
   *
   * 没进 PlayState（编辑器预览之类）时按原速算。
   */
  static function currentSongScrollMultiplier():Float
  {
    final state:Null<PlayState> = PlayState.instance;
    if (state == null) return 1.0;

    return Preferences.getSongScrollSpeed(Preferences.songScrollSpeedKey(state.currentSong?.id, state.currentVariation));
  }

  var _conductorInUse:Null<Conductor>;

  function get_conductorInUse():Conductor
  {
    if (_conductorInUse == null) return Conductor.instance;
    return _conductorInUse;
  }

  function set_conductorInUse(value:Conductor):Conductor
  {
    return _conductorInUse = value;
  }

  /**
   * Whether the game should auto position notes.
   */
  public var customPositionData:Bool = false;

  /**
   * The notes currently being rendered on the strumline.
   * This group iterates over this every frame to update note positions.
   * The PlayState also iterates over this to calculate user inputs.
   */
  public var notes:FlxTypedSpriteGroup<NoteSprite>;

  /**
   * The hold notes currently being rendered on the strumline.
   * This group iterates over this every frame to update hold note positions.
   * The PlayState also iterates over this to calculate user inputs.
   */
  public var holdNotes:FlxTypedSpriteGroup<SustainTrail>;

  /**
   * A signal that is dispatched when a note is spawned and heading towards the strumline.
   */
  public var onNoteIncoming:FlxTypedSignal<NoteSprite->Void>;

  var background:FunkinSprite;

  /**
   * The strumline notes (the receptors) themselves.
   */
  public var strumlineNotes:FlxTypedSpriteGroup<StrumlineNote>;

  var noteSplashes:FlxTypedSpriteGroup<NoteSplash>;

  /**
   * Hold note covers.
   */
  public var noteHoldCovers:FlxTypedSpriteGroup<NoteHoldCover>;

  var notesVwoosh:FlxTypedSpriteGroup<NoteSprite>;
  var holdNotesVwoosh:FlxTypedSpriteGroup<SustainTrail>;

  final noteStyle:NoteStyle;

  /**
   * `note.kind` → 皮肤 / 是否计分。
   *
   * `buildNoteSprite()` 每生成一颗音符都要问一次，而 `NoteKindManager.getNoteStyle()`
   * 内部会查两次注册表。kind 是有限的字符串集合，缓存住即可。
   */
  var kindStyleCache:Map<String, NoteKindInfo> = new Map();

  var noteSpacingScale:Float = 1;

  /**
   * 每个 receptor 的「正常」本地 x（相对本组），构造时记录一次。
   *
   * Psych 脚本可以直接写 `playerStrums[i].x` / `opponentStrums[i].x`（Show Time!、
   * MythsOfTubbyland 的 lakeside 会把玩家箭头整列搬到屏幕中间）。音符要跟着走，
   * 位移量必须用「当前本地 x - 这个基准」算；直接拿 receptor.x 当基准会把
   * INITIAL_OFFSET / noteStyle 的视觉偏移重复加到音符上。
   */
  var strumBaseLocal:Array<Float> = [0, 0, 0, 0];

  /**
   * 音符是否**直接落在 receptor 的 x 上**（Psych 的 `Note.x = strum.x`）。
   *
   * Psych 的 note skin（`arrowSkin`）里，receptor 和音符头切自**同一张图集**、用**同一套缩放**，
   * 所以 Psych 只做一件事：`x = strumX + offsetX`，两张 160² 的帧完全重合，画面自然对齐。
   *
   * V-Slice 默认皮肤是两套不同的图集（音符头比 receptor 窄），靠 `(noteW - STRUMLINE_SIZE)/2`
   * 把音符头居中到 104 宽的 receptor 上。把这套算法套到 Psych skin 上就会偏：
   * V-Slice 的 `playerStrumline.x` 还带着 `INITIAL_OFFSET`(-28.6)，两套算法叠加后
   * lakeside 的音符比判定区偏右约 50px（截图实锤）。
   *
   * 因此：应用了 Psych `arrowSkin` 时打开这个开关，音符 x 直接等于 receptor x。
   */
  public var useReceptorXLayout:Bool = false;

  /**
   * The scale of the strumline. Use this to resize it rather than setting the scale directly.
   */
  public var strumlineScale(default, null):FlxPoint;

  // Ghost Tapping 已改为运行时设置（Preferences.ghostTapping），不再走编译开关。
  var ghostTapTimer:Float = 0.0;

  /**
   * Handles note vibrations for this strumline
   */
  public var noteVibrations:NoteVibrationsHandler = new NoteVibrationsHandler();

  final inArrowControlSchemeMode:Bool = #if mobile (Preferences.controlsScheme == FunkinHitboxControlSchemes.Arrows
    && !ControlsHandler.hasExternalInputDevice) #else false #end;

  /**
   * Whether the strumline is downscroll.
   */
  public var isDownscroll:Bool = #if mobile (Preferences.controlsScheme == FunkinHitboxControlSchemes.Arrows
    && !ControlsHandler.hasExternalInputDevice)
    || #end Preferences.downscroll;

  /**
   * The note data for the song. Should NOT be altered after the song starts (but we alter it in OffsetState :DDD),
   * so we can easily rewind.
   */
  public var noteData:Array<SongNoteData> = [];

  /**
   * The index of the next note to be rendered.
   * This is used to avoid splicing the noteData array, which is slow.
   * It is incremented every time a note is rendered.
   */
  public var nextNoteIndex:Int = -1;

  /**
   * Indicates which keys are pressed for which directions.
   * The direction is pressed as long as at least one key is held,
   * and released when no keys are held.
   */
  var heldKeys:Array<Array<Int>>;

  static final BACKGROUND_PAD:Int = 16;

  public function new(noteStyle:NoteStyle, isPlayer:Bool, ?scrollSpeed:Float)
  {
    super();

    this.isPlayer = isPlayer;
    this.noteStyle = noteStyle;

    this.strumlineNotes = new FlxTypedSpriteGroup<StrumlineNote>();
    this.strumlineNotes.zIndex = 10;
    this.add(this.strumlineNotes);

    // Hold notes are added first so they render behind regular notes.
    this.holdNotes = new FlxTypedSpriteGroup<SustainTrail>();
    this.holdNotes.zIndex = 20;
    this.add(this.holdNotes);

    this.holdNotesVwoosh = new FlxTypedSpriteGroup<SustainTrail>();
    this.holdNotesVwoosh.zIndex = 21;
    this.add(this.holdNotesVwoosh);

    this.notes = new FlxTypedSpriteGroup<NoteSprite>();
    this.notes.zIndex = 30;
    this.add(this.notes);

    this.notesVwoosh = new FlxTypedSpriteGroup<NoteSprite>();
    this.notesVwoosh.zIndex = 31;
    this.add(this.notesVwoosh);

    this.noteHoldCovers = new FlxTypedSpriteGroup<NoteHoldCover>(0, 0, 4);
    this.noteHoldCovers.zIndex = 40;
    this.add(this.noteHoldCovers);

    this.noteSplashes = new FlxTypedSpriteGroup<NoteSplash>(0, 0, NOTE_SPLASH_CAP);
    this.noteSplashes.zIndex = 50;
    this.add(this.noteSplashes);

    var backgroundWidth:Float = KEY_COUNT * Strumline.NOTE_SPACING + BACKGROUND_PAD * 2;
    #if mobile
    if (inArrowControlSchemeMode && isPlayer)
    {
      backgroundWidth = backgroundWidth * 1.84;
    }
    #end
    this.background = new FunkinSprite(0, 0).makeSolidColor(Std.int(backgroundWidth), FlxG.height, 0xFF000000);
    // Convert the percent to a number between 0 and 1.
    this.background.alpha = Preferences.strumlineBackgroundOpacity / 100.0;
    this.background.scrollFactor.set(0, 0);
    this.background.x = -BACKGROUND_PAD;
    #if mobile
    if (inArrowControlSchemeMode && isPlayer) this.background.x -= 100;
    #end
    this.add(this.background);

    strumlineScale = new FlxCallbackPoint(strumlineScaleCallback);

    this.refresh();

    this.onNoteIncoming = new FlxTypedSignal<NoteSprite->Void>();
    resetScrollSpeed(scrollSpeed);

    for (i in 0...KEY_COUNT)
    {
      var child:StrumlineNote = new StrumlineNote(noteStyle, isPlayer, DIRECTIONS[i]);
      child.x = getXPos(DIRECTIONS[i]);
      child.x += INITIAL_OFFSET;
      child.y = 0;
      noteStyle.applyStrumlineOffsets(child);
      this.strumlineNotes.add(child);
      // 记下 receptor 的「正常」本地 x。脚本（Psych 的 `playerStrums[i].x = ...`）会把它搬走，
      // 音符要靠这个基准算位移量，而不能拿 脚本写的绝对 x 当基准
      // （receptor 的 x 含 INITIAL_OFFSET 与 noteStyle 偏移，直接当基准会把这段视觉修正
      //  叠加到音符上，整列音符向右偏 ~28px）。
      this.strumBaseLocal[i] = child.x - this.x;
    }

    this.heldKeys = [];
    for (i in 0...KEY_COUNT)
    {
      this.heldKeys[i] = [];
    }

    strumlineScale.set(1, 1);

    // This MUST be true for children to update!
    this.active = true;
  }

  override function set_y(value:Float):Float
  {
    super.set_y(value);

    // Keep the background on the screen.
    if (this.background != null) this.background.y = 0;

    return value;
  }

  override function set_alpha(value:Float):Float
  {
    super.set_alpha(value);

    this.background.alpha = Preferences.strumlineBackgroundOpacity / 100.0 * alpha;

    return value;
  }

  /**
   * Refresh the strumline, sorting its children by z-index.
   */
  public function refresh():Void
  {
    sort(SortUtil.byZIndex, FlxSort.ASCENDING);
  }

  override function get_width():Float
  {
    if (strumlineScale == null) strumlineScale = new FlxCallbackPoint(strumlineScaleCallback);

    return KEY_COUNT * Strumline.NOTE_SPACING * noteSpacingScale * strumlineScale.x;
  }

  public override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    // 音符位置 / 长条裁剪都是 conductor 时间的纯函数（每 tick 从歌曲时间直接算出），
    // 不靠 elapsed 积分 —— 跳过 tick 不会累积误差。
    // 「无限制帧率」开启时 update 每帧都跑（几百上千次/秒），下面的逐音符循环 +
    // 长条顶点重算就成了箭头最重的一块：这里节流到固定上限（240Hz），把 CPU 开销封顶。
    // 有帧率上限时 elapsed 恒 ≥ 间隔，行为与逐帧执行完全一致。
    notesLogicAccumulator += elapsed;
    if (notesLogicAccumulator >= NOTES_LOGIC_MIN_INTERVAL)
    {
      // 卡顿恢复（elapsed 巨大）时直接清零，避免连环补跑。
      if (notesLogicAccumulator > NOTES_LOGIC_MIN_INTERVAL * 4) notesLogicAccumulator = 0;
      else
        notesLogicAccumulator -= NOTES_LOGIC_MIN_INTERVAL;

      // ★ 歌曲时间没变（暂停菜单开着、曲子还没开始、或停播）时整段跳过。
      //
      // 音符位置与长条裁剪都是歌曲时间的纯函数，时间不变则结果不变 —— 但逐音符循环
      // 仍然每 tick 跑一遍，8 条轨 × 240Hz 全在做无用功。这一条就是「暂停时箭头还在吃 CPU」
      // 的来源。source-nf 的 `StrumNote.update` 同样只在必要时才动。
      final position:Float = conductorInUse.songPosition;
      if (Math.abs(position - lastNotesLogicPosition) > 0.0001)
      {
        lastNotesLogicPosition = position;
        updateNotes();
      }
    }

    updateGhostTapTimer(elapsed);
  }

  /**
   * @return `true` if no notes are in range of the strumline and the player can spam without penalty.
   */
  public function mayGhostTap():Bool
  {
    // Any notes in range of the strumline.
    // 用布尔版而不是 `getNotesMayHit().length`：那里会分配数组，而这里只是判有无。
    if (hasNotesMayHit()) return false;

    // Any hold notes in range of the strumline.
    if (hasHoldNotesHitOrMissed()) return false;

    // Note has been hit recently.
    if (ghostTapTimer > 0.0) return false;

    // **yippee**
    return true;
  }

  /**
   * Return notes that are within `Constants.HIT_WINDOW` ms of the strumline.
   * @return An array of `NoteSprite` objects.
   */
  public function getNotesMayHit():Array<NoteSprite>
  {
    return notes.members.filter(function(note:NoteSprite)
    {
      return note != null && note.alive && !note.hasBeenHit && note.mayHit;
    });
  }

  /** {@link getNotesMayHit} 的无分配版：只判有无，找到第一颗就返回。 */
  public function hasNotesMayHit():Bool
  {
    for (note in notes.members)
    {
      if (note != null && note.alive && !note.hasBeenHit && note.mayHit) return true;
    }

    return false;
  }

  /**
   * Return hold notes that are within `Constants.HIT_WINDOW` ms of the strumline.
   * @return An array of `SustainTrail` objects.
   */
  public function getHoldNotesHitOrMissed():Array<SustainTrail>
  {
    return holdNotes.members.filter(function(holdNote:SustainTrail)
    {
      return holdNote != null && holdNote.alive && (holdNote.hitNote || holdNote.missedNote);
    });
  }

  /** {@link getHoldNotesHitOrMissed} 的无分配版。 */
  public function hasHoldNotesHitOrMissed():Bool
  {
    for (holdNote in holdNotes.members)
    {
      if (holdNote != null && holdNote.alive && (holdNote.hitNote || holdNote.missedNote)) return true;
    }

    return false;
  }

  /**
   * Get a note sprite corresponding to the given note data.
   * @param target The note data for the note sprite.
   * @return The note sprite.
   */
  public function getNoteSprite(target:SongNoteData):NoteSprite
  {
    if (target == null) return null;

    for (note in notes.members)
    {
      if (note == null) continue;
      if (note.alive) continue;

      if (note.noteData == target) return note;
    }

    return null;
  }

  /**
   * Get a hold note sprite corresponding to the given note data.
   * @param target The note data for the hold note.
   * @return The hold note sprite.
   */
  public function getHoldNoteSprite(target:SongNoteData):SustainTrail
  {
    if (target == null || ((target.length ?? 0.0) <= 0.0)) return null;

    for (holdNote in holdNotes.members)
    {
      if (holdNote == null) continue;
      if (holdNote.alive) continue;

      if (holdNote.noteData == target) return holdNote;
    }

    return null;
  }

  /**
   * Call this when resetting the playstate.
   */
  public function vwooshNotes():Void
  {
    var vwooshTime:Float = 0.5;

    for (note in notes.members)
    {
      if (note == null) continue;
      if (!note.alive) continue;

      notes.remove(note);
      notesVwoosh.add(note);

      var targetY:Float = FlxG.height + note.y;
      if (isDownscroll) targetY = note.y - FlxG.height;
      FlxTween.tween(note, {y: targetY}, vwooshTime, {
        ease: FlxEase.expoIn,
        onComplete: function(twn)
        {
          note.kill();
          notesVwoosh.remove(note, true);
          note.destroy();
        }
      });
    }

    for (holdNote in holdNotes.members)
    {
      if (holdNote == null) continue;
      if (!holdNote.alive) continue;

      holdNotes.remove(holdNote);
      holdNotesVwoosh.add(holdNote);

      var targetY:Float = FlxG.height + holdNote.y;
      if (isDownscroll) targetY = holdNote.y - FlxG.height;
      FlxTween.tween(holdNote, {y: targetY}, vwooshTime, {
        ease: FlxEase.expoIn,
        onComplete: function(twn)
        {
          holdNote.kill();
          holdNotesVwoosh.remove(holdNote, true);
          holdNote.destroy();
        }
      });
    }
  }

  /**
   * Enter mini mode, which displays only small strumline notes
   * @param scale scale of strumline
   */
  public function enterMiniMode(scale:Float = 1):Void
  {
    forEach(function(obj:flixel.FlxObject):Void
    {
      if (obj != strumlineNotes) obj.visible = false;
    });

    this.strumlineScale.set(scale, scale);
  }

  /**
   * Called whenever the `strumlineScale` value is updated.
   * @param Scale The new value.
   */
  function strumlineScaleCallback(scale:FlxPoint):Void
  {
    strumlineNotes.forEach(function(note:StrumlineNote):Void
    {
      var styleScale = noteStyle.getStrumlineScale();
      note.scale.set(styleScale * scale.x, styleScale * scale.y);
    });
    setNoteSpacing(noteSpacingScale);
  }

  /**
   * Set note spacing scale
   * @param multiplier multiply x position
   */
  public function setNoteSpacing(multiplier:Float = 1):Void
  {
    noteSpacingScale = multiplier;

    for (i in 0...KEY_COUNT)
    {
      var direction = Strumline.DIRECTIONS[i];
      var note = getByDirection(direction);
      note.x = getXPos(DIRECTIONS[i]) + this.strumlineNotes.x;
      note.x += INITIAL_OFFSET;
      note.y = this.strumlineNotes.y;
      noteStyle.applyStrumlineOffsets(note);
    }

    captureStrumBaseLocal();
  }

  /**
   * 把每个 receptor 的「正常」本地 x 重新记一遍。
   *
   * 构造时记过一次，但之后会有人动 receptor：`noteStyle.applyStrumlineOffsets()`、
   * `PsychNoteSkins.applyToStrum()`(换 skin 后的 updateHitbox/centerOffsets)、
   * `setNoteSpacing()`。基准过期会让音符按错的位移量跑（整列偏几十像素），所以换完皮肤后要再记一次。
   */
  public function captureStrumBaseLocal():Void
  {
    for (i in 0...KEY_COUNT)
    {
      var note:Null<StrumlineNote> = getByIndex(i);
      if (note == null) continue;
      strumBaseLocal[i] = note.x - this.x;
    }
  }

  /**
   * For a note's strumTime, calculate its Y position relative to the strumline.
   * NOTE: Assumes Conductor and PlayState are both initialized.
   * @param strumTime
   * @return Float
   * Reverse of vwooshNotes, we bring the notes IN (by their offsets)
   */
  public function vwooshInNotes():Void
  {
    var vwooshTime:Float = 0.5;

    for (note in notes.members)
    {
      if (note == null) continue;
      if (!note.alive) continue;

      note.yOffset = 200;
      if (isDownscroll)
      {
        note.yOffset = -200;
      }
      FlxTween.tween(note, {yOffset: 0}, vwooshTime, {
        ease: FlxEase.expoOut,
        onComplete: function(twn)
        {
          note.yOffset = 0;
        }
      });
    }

    for (holdNote in holdNotes.members)
    {
      if (holdNote == null) continue;
      if (!holdNote.alive) continue;

      holdNote.yOffset = 200;
      if (isDownscroll)
      {
        holdNote.yOffset = -200;
      }
      FlxTween.tween(holdNote, {yOffset: 0}, vwooshTime, {
        ease: FlxEase.expoOut,
        onComplete: function(twn)
        {
          holdNote.yOffset = 0;
        }
      });
    }
  }

  /**
   * 让一个音符跟着它自己的 receptor 走（Psych 的 `Note.followStrumNote`）。
   *
   * @param note 滚动中的音符。
   * @param strumNote 它那条 receptor。
   */
  inline function applyStrumFollow(note:NoteSprite, strumNote:StrumlineNote):Void
  {
    if (note.copyX)
    {
      final lane:Int = Std.int(note.direction) % KEY_COUNT;
      note.x = note.baseX + ((strumNote.x - this.x) - strumBaseLocal[lane]) + note.offsetX;
    }

    // Psych's `Note.copyAlpha`: the lane can be hidden by writing the receptor's alpha alone
    // (`opponentStrums[i].alpha = 0`), so the scrolling notes have to follow it too.
    if (note.copyAlpha) note.alpha = strumNote.alpha * note.multAlpha;
  }

  /**
   * 长条版的 {@link applyStrumFollow}（Psych 的 `Note.followStrumNote` 对 sustain 的分支）。
   */
  inline function applyHoldStrumFollow(holdNote:SustainTrail, strumNote:StrumlineNote):Void
  {
    final lane:Int = Std.int(holdNote.noteDirection) % KEY_COUNT;
    holdNote.x = holdNote.baseX + ((strumNote.x - this.x) - strumBaseLocal[lane]);
    if (holdNote.copyAlpha) holdNote.alpha = strumNote.alpha * holdNote.multAlpha;
  }

  /**
   * 立刻把 receptor 的 x/alpha 推给已经在屏幕上的音符与长条。
   *
   * `updateNotes()` 每帧也会做同样的事，但脚本写 receptor 是在 `onUpdatePost` 里 ——
   * 也就是本帧的 `updateNotes()` 已经跑完之后。脚本隐藏一整条轨道
   * （`setPropertyFromGroup('opponentStrums', i, 'alpha', 0)`）时，音符会多活一帧；
   * 对「只在这一帧里短暂显示」的演出（换轨、闪烁）来说那一帧就会露出来。
   * 脚本一写 receptor，这里顺手同步一次，画面和判定当帧就一致。
   */
  public function syncNotesToStrums():Void
  {
    if (customPositionData) return;

    for (note in notes.members)
    {
      if (note == null || !note.alive) continue;
      applyStrumFollow(note, getByDirection(note.direction));
    }

    for (holdNote in holdNotes.members)
    {
      if (holdNote == null || !holdNote.alive) continue;
      applyHoldStrumFollow(holdNote, getByDirection(holdNote.noteDirection));
    }
  }

  /**
   * Called every frame to update the position and hitbox of each child note.
   */
  public function updateNotes():Void
  {
    if (noteData.length == 0) return;

    // Ensure note data gets reset if the song happens to loop.
    // NOTE: I had to remove this line because it was causing notes visible during the countdown to be placed multiple times.
    // I don't remember what bug I was trying to fix by adding this.
    // if (conductorInUse.currentStep == 0) nextNoteIndex = 0;

    var songStart:Float = PlayState.instance?.startTimestamp ?? 0.0;
    var hitWindowStart:Float = conductorInUse.songPosition - Constants.HIT_WINDOW_MS;
    var renderWindowStart:Float = conductorInUse.songPosition + renderDistanceMs;

    for (noteIndex in nextNoteIndex...noteData.length)
    {
      var note:Null<SongNoteData> = noteData[noteIndex];
      if (note == null) continue; // Note is blank
      if (note.time < songStart || note.time < hitWindowStart)
      {
        // Note is in the past, skip it.
        nextNoteIndex = noteIndex + 1;
        continue;
      }
      if (note.time > renderWindowStart) break; // Note is too far ahead to render

      // trace("Strumline: Rendering note at index " + noteIndex + " with strum time " + note.time);

      var noteSprite:NoteSprite = buildNoteSprite(note);

      if (note.length > 0)
      {
        noteSprite.holdNoteSprite = buildHoldNoteSprite(note);
      }

      nextNoteIndex = noteIndex + 1; // Increment the nextNoteIndex rather than splicing the array, because splicing is slow.

      onNoteIncoming.dispatch(noteSprite);
    }

    // Update rendering of notes.
    for (note in notes.members)
    {
      if (note == null || !note.alive) continue;
      // Set the note's position.
      if (!customPositionData)
      {
        var strumNote:StrumlineNote = getByDirection(note.direction);
        if (note.copyY)
        {
          note.y = strumNote.y
            - INITIAL_OFFSET
            + GRhythmUtil.getNoteY(note.strumTime, scrollSpeed, isDownscroll, conductorInUse)
            + note.yOffset
            // Psych's `Note.offsetY` (source-p `objects/Note.hx`): added straight into the vertical
            // strum-follow calculation. Always 0 unless a mod writes it, so this is a no-op by default.
            + note.offsetY;
        }

        // Psych notes follow their individual receptor rather than the strumline container.
        // 用「receptor 相对自己正常位置的位移量」平移 build 时算好的 x，而不是直接对齐
        // receptor.x —— 后者含 INITIAL_OFFSET / noteStyle 偏移，会让整列音符偏右约 28px。
        applyStrumFollow(note, strumNote);
      }

      // If the note is miss
      var isOffscreen:Bool = isDownscroll ? note.y > FlxG.height : note.y < -note.height;
      if (note.handledMiss && isOffscreen)
      {
        killNote(note);
      }
    }

    // Update rendering of hold notes.
    for (holdNote in holdNotes.members)
    {
      if (holdNote == null || !holdNote.alive) continue;
      var strumNote:StrumlineNote = getByDirection(holdNote.noteDirection);
      if (!customPositionData)
      {
        applyHoldStrumFollow(holdNote, strumNote);
      }

      if (conductorInUse.songPosition > holdNote.strumTime && holdNote.hitNote && !holdNote.missedNote)
      {
        if (isPlayer && !isKeyHeld(holdNote.noteDirection))
        {
          // Stopped pressing the hold note.
          playStatic(holdNote.noteDirection);
          holdNote.missedNote = true;
          holdNote.visible = true;
          holdNote.alpha = 0.0; // Completely hide the dropped hold note.
        }
      }

      final magicNumberIGuess:Float = 8;
      var renderWindowEnd:Float = holdNote.strumTime + holdNote.fullSustainLength + Constants.HIT_WINDOW_MS + (renderDistanceMs / magicNumberIGuess);

      if (holdNote.missedNote && conductorInUse.songPosition >= renderWindowEnd)
      {
        // Hold note is offscreen, kill it.
        holdNote.visible = false;
        holdNote.kill(); // Do not destroy! Recycling is faster.
      }
      else if (holdNote.hitNote && holdNote.sustainLength <= 0)
      {
        if (isPlayer)
        {
          // Hold note's final vibration.
          noteVibrations.tryHoldNoteVibration(true);
        }

        // Hold note is completed, kill it.
        if (isKeyHeld(holdNote.noteDirection))
        {
          playPress(holdNote.noteDirection);
        }
        else
        {
          playStatic(holdNote.noteDirection);
        }

        if (holdNote.cover != null && isPlayer)
        {
          holdNote.cover.playEnd();
        }
        else if (holdNote.cover != null)
        {
          // *lightning* *zap* *crackle*
          holdNote.cover.visible = false;
          holdNote.cover.kill();
        }

        holdNote.visible = false;
        holdNote.kill();
      }
      else if (holdNote.missedNote && (holdNote.fullSustainLength > holdNote.sustainLength))
      {
        // Hold note was dropped before completing, keep it in its clipped state.
        holdNote.visible = true;

        var yOffset:Float = (holdNote.fullSustainLength - holdNote.sustainLength) * Constants.PIXELS_PER_MS;

        if (!customPositionData)
        {
          if (isDownscroll)
          {
            holdNote.y = strumNote.y
              - INITIAL_OFFSET
              + GRhythmUtil.getNoteY(holdNote.strumTime, scrollSpeed, isDownscroll, conductorInUse)
              - holdNote.height
              + STRUMLINE_SIZE / 2
              + holdNote.yOffset;
          }
          else
          {
            holdNote.y = strumNote.y
              - INITIAL_OFFSET
              + GRhythmUtil.getNoteY(holdNote.strumTime, scrollSpeed, isDownscroll, conductorInUse)
              + yOffset
              + STRUMLINE_SIZE / 2
              + holdNote.yOffset;
          }
        }

        // Clean up the cover.
        if (holdNote.cover != null)
        {
          holdNote.cover.visible = false;
          holdNote.cover.kill();
        }
      }
      else if (conductorInUse.songPosition > holdNote.strumTime && holdNote.hitNote)
      {
        // Hold note is currently being hit, clip it off.
        holdConfirm(holdNote.noteDirection);
        holdNote.visible = true;

        holdNote.sustainLength = (holdNote.strumTime + holdNote.fullSustainLength) - conductorInUse.songPosition;

        if (holdNote.sustainLength <= 10)
        {
          holdNote.visible = false;
        }

        if (!customPositionData)
        {
          if (isDownscroll)
          {
            holdNote.y = strumNote.y - INITIAL_OFFSET - holdNote.height + STRUMLINE_SIZE / 2;
          }
          else
          {
            holdNote.y = strumNote.y - INITIAL_OFFSET + STRUMLINE_SIZE / 2;
          }
        }
      }
      else
      {
        // Hold note is new, render it normally.
        holdNote.visible = true;

        if (!customPositionData)
        {
          if (isDownscroll)
          {
            holdNote.y = strumNote.y
              - INITIAL_OFFSET
              + GRhythmUtil.getNoteY(holdNote.strumTime, scrollSpeed, isDownscroll, conductorInUse)
              - holdNote.height
              + STRUMLINE_SIZE / 2
              + holdNote.yOffset;
          }
          else
          {
            holdNote.y = strumNote.y
              - INITIAL_OFFSET
              + GRhythmUtil.getNoteY(holdNote.strumTime, scrollSpeed, isDownscroll, conductorInUse)
              + STRUMLINE_SIZE / 2
              + holdNote.yOffset;
          }
        }
      }
    } // Update rendering of pressed keys.

    for (dir in DIRECTIONS)
    {
      if (isKeyHeld(dir) && getByDirection(dir).getCurrentAnimation() == "static")
      {
        playPress(dir);
      }

      // Added this to prevent sustained vibrations not ending issue.
      if (!isKeyHeld(dir) && isPlayer) noteVibrations.noteStatuses[dir] = NoteStatus.idle;
    }
  }

  /**
   * Return notes that are within, or way after, `Constants.HIT_WINDOW` ms of the strumline.
   * @return An array of `NoteSprite` objects.
   */
  public function getNotesOnScreen():Array<NoteSprite>
  {
    return notes.members.filter(function(note:NoteSprite)
    {
      return note != null && note.alive && !note.hasBeenHit;
    });
  }

  /**
   * 每帧都要问「还有没有音符在判定区」，这个版本不分配数组、找到第一颗就返回。
   *
   * `getNotesOnScreen()` 供外部拿列表用；内部只判有无时走这里，
   * 省掉每帧一条数组 + 一个闭包。
   */
  public function hasNotesOnScreen():Bool
  {
    for (note in notes.members)
    {
      if (note != null && note.alive && !note.hasBeenHit) return true;
    }

    return false;
  }

  function updateGhostTapTimer(elapsed:Float):Void
  {
    // If it's still our turn, don't update the ghost tap timer.
    if (hasNotesOnScreen()) return;

    ghostTapTimer -= elapsed;

    if (ghostTapTimer <= 0)
    {
      ghostTapTimer = 0;
    }
  }

  /**
   * Called when the PlayState skips a large amount of time forward or backward.
   */
  public function handleSkippedNotes():Void
  {
    // By calling clean(), we remove all existing notes so they can be re-added.
    clean();
    // By setting noteIndex to 0, the next update will skip past all the notes that are in the past.
    nextNoteIndex = 0;
  }

  /**
   * Called on each beat of the song.
   */
  public function onBeatHit():Void
  {
    // why are we doing this every beat? >:(
    if (notes.members.length > 1) notes.members.insertionSort(compareNoteSprites.bind(FlxSort.ASCENDING));

    if (holdNotes.members.length > 1) holdNotes.members.insertionSort(compareHoldNoteSprites.bind(FlxSort.ASCENDING));
  }

  /**
   * Called when a key is pressed.
   * @param dir The direction of the key that was pressed.
   * @param keyCode The key input used to press the direction. Used to distinguish when two keys for the same direction are pressed.
   */
  public function pressKey(dir:NoteDirection, keyCode:Int):Void
  {
    if (psychInputBlocked) return;
    heldKeys[dir].push(keyCode);
  }

  /**
   * Drop every held key, used when Psych's `strumsBlocked` flips on so keys held across the
   * switch cannot keep auto-hitting notes.
   */
  public function clearHeldKeys():Void
  {
    if (heldKeys == null) return;
    for (i in 0...heldKeys.length)
    {
      if (heldKeys[i] != null) heldKeys[i].clear();
    }
  }

  /**
   * Called when a key is released.
   * @param dir The direction of the key that was released.
   * @param keyCode The key input used to press the direction. Used to distinguish when two keys for the same direction are pressed.
   *   If null, all keys for the direction are released.
   */
  public function releaseKey(dir:NoteDirection, ?keyCode:Int):Void
  {
    if (keyCode == null)
    {
      heldKeys[dir].clear();
    }
    else
    {
      heldKeys[dir].remove(keyCode);
    }
  }

  /**
   * Check if a key is held down.
   * @param dir The direction of the key to check.
   * @return `true` if the key is held down, `false` otherwise.
   */
  public function isKeyHeld(dir:NoteDirection):Bool
  {
    return heldKeys[dir].length > 0;
  }

  /**
   * Called when the song is reset.
   * Removes any special animations and the like.
   * Doesn't reset the notes from the chart, that's handled by the PlayState.
   */
  public function clean():Void
  {
    for (note in notes.members)
    {
      if (note == null) continue;
      killNote(note);
    }

    for (holdNote in holdNotes.members)
    {
      if (holdNote == null) continue;
      holdNote.kill();
    }

    for (splash in noteSplashes)
    {
      if (splash == null) continue;
      splash.kill();
    }

    for (cover in noteHoldCovers)
    {
      if (cover == null) continue;
      cover.kill();
    }

    heldKeys = [[], [], [], []];

    for (dir in DIRECTIONS)
    {
      playStatic(dir);
    }
    resetScrollSpeed();

    ghostTapTimer = 0;
  }

  /**
   * Apply note data from a chart to this strumline.
   * Note data should be valid and apply only to this strumline.
   * @param data The note data to apply.
   */
  public function applyNoteData(data:Array<SongNoteData>):Void
  {
    this.notes.clear();

    this.noteData = data.copy();
    this.nextNoteIndex = 0;

    // Sort the notes by strumtime.
    this.noteData.insertionSort(compareNoteData.bind(FlxSort.ASCENDING));

    // 在开歌前把精灵池建好：音符滚动起来那一刻再 `new` 会掉帧。
    prewarmNotePool(PREWARM_NOTE_COUNT);
  }

  /**
   * 预建音符精灵池。
   *
   * `new NoteSprite(noteStyle)` 会在构造里 `setupNoteGraphic()`（建帧 + 四组动画），
   * 所以那批工作也一起在这里做掉；记下 `appliedNoteStyleId` 后，
   * 开歌时第一次 `buildNoteSprite()` 直接走快路径，不再扫图集。
   *
   * `add()` 出来的成员是 alive 的，必须立刻 `kill()` —— `getFirstAvailable()` 只认
   * `exists == false` 的成员。
   */
  function prewarmNotePool(count:Int):Void
  {
    final info:NoteKindInfo = resolveKindStyle(null);

    while (this.notes.length < count)
    {
      final sprite:NoteSprite = new NoteSprite(noteStyle);
      sprite.appliedNoteStyleId = info.style.id;
      this.notes.add(sprite);
      sprite.kill();
    }
  }

  /**
   * Add a note data to the strumline.
   * This will not remove existing notes, so you should call `applyNoteData` if you want to reset the strumline.
   * @param note The note data to add.
   * @param sort Whether to sort the note data after adding.
   */
  public function addNoteData(note:SongNoteData, sort:Bool = true):Void
  {
    if (note == null) return;

    this.noteData.push(note);
    if (sort) this.noteData.sort(compareNoteData.bind(FlxSort.ASCENDING));
  }

  /**
   * Hit a note.
   * @param note The note to hit.
   * @param removeNote True to remove the note immediately, false to make it transparent and let it move offscreen.
   */
  public function hitNote(note:NoteSprite, removeNote:Bool = true):Void
  {
    playConfirm(note.direction);
    note.hasBeenHit = true;

    if (removeNote)
    {
      killNote(note);
    }
    else
    {
      note.alpha = 0.5;
      note.desaturate();
    }

    if (note.holdNoteSprite != null)
    {
      note.holdNoteSprite.hitNote = true;
      note.holdNoteSprite.missedNote = false;

      note.holdNoteSprite.sustainLength = Math.min(note.holdNoteSprite.fullSustainLength,
        (note.holdNoteSprite.strumTime + note.holdNoteSprite.fullSustainLength) - conductorInUse.songPosition);
    }

    ghostTapTimer = Constants.GHOST_TAP_DELAY;
  }

  /**
   * Kill a note heading towards the strumline.
   * @param note The note to kill. Gets recycled and reused for performance.
   */
  public function killNote(note:NoteSprite):Void
  {
    if (note == null) return;
    note.visible = false;
    note.kill();

    if (note.holdNoteSprite != null)
    {
      note.holdNoteSprite.missedNote = true;
      note.holdNoteSprite.visible = false;
    }
  }

  /**
   * Get a strumline note sprite by its index.
   * @param index The index of the note to get.
   * @return The note.
   */
  public function getByIndex(index:Int):StrumlineNote
  {
    return this.strumlineNotes.members[index];
  }

  /**
   * Get a strumline note sprite by its direction.
   * @param direction The direction of the note to get.
   * @return The note.
   */
  public function getByDirection(direction:NoteDirection):StrumlineNote
  {
    // updateNotes() 每个 tick 都会对每颗音符 / 长条调一次这里，
    // 别用 `DIRECTIONS.indexOf`（每次遍历数组）—— switch 直取下标。
    return getByIndex(switch (direction)
    {
      case NoteDirection.LEFT: 0;
      case NoteDirection.DOWN: 1;
      case NoteDirection.UP: 2;
      case NoteDirection.RIGHT: 3;
    });
  }

  /**
   * Play a static animation for a given direction.
   * @param direction The direction of the note to play the static animation for.
   */
  public function playStatic(direction:NoteDirection):Void
  {
    getByDirection(direction).playStatic();

    if (isPlayer) noteVibrations.noteStatuses[direction] = NoteStatus.idle;
  }

  /**
   * Play a press animation for a given direction.
   * @param direction The direction of the note to play the press animation for.
   */
  public function playPress(direction:NoteDirection):Void
  {
    getByDirection(direction).playPress();

    if (isPlayer) noteVibrations.noteStatuses[direction] = NoteStatus.pressed;
  }

  /**
   * Play a confirm animation for a given direction.
   * @param direction The direction of the note to play the confirm animation for.
   */
  public function playConfirm(direction:NoteDirection):Void
  {
    getByDirection(direction).playConfirm();

    if (isPlayer) noteVibrations.noteStatuses[direction] = NoteStatus.confirm;
  }

  /**
   * Play a confirm animation for a hold note.
   * @param direction The direction of the note to play the confirm animation for.
   */
  public function holdConfirm(direction:NoteDirection):Void
  {
    getByDirection(direction).holdConfirm();

    if (isPlayer) noteVibrations.noteStatuses[direction] = NoteStatus.holdConfirm;
  }

  /**
   * Check if a given direction is playing the confirm animation.
   * @param direction The direction of the note to check.
   * @return `true` if the note is playing the confirm animation, `false` otherwise.
   */
  public function isConfirm(direction:NoteDirection):Bool
  {
    return getByDirection(direction).isConfirm();
  }

  /**
   * Play a note splash for a given direction.
   * @param direction The direction of the note to play the splash animation for.
   */
  public function playNoteSplash(direction:NoteDirection):Void
  {
    if (!showNotesplash) return;
    if (!noteStyle.isNoteSplashEnabled()) return;

    var splash:NoteSplash = this.constructNoteSplash();

    if (splash != null)
    {
      splash.play(direction);

      var strumNote:StrumlineNote = getByDirection(direction);
      splash.x = strumNote.x;
      splash.x += noteStyle.getSplashOffsets()[0] * splash.scale.x;

      splash.y = strumNote.y;
      splash.y -= INITIAL_OFFSET;
      splash.y += noteStyle.getSplashOffsets()[1] * splash.scale.y;

      splash.graphic.destroyOnNoUse = false;
    }
  }

  /**
   * Play a note hold cover for a given hold note.
   * @param holdNote The hold note to play the cover animation for.
   */
  public function playNoteHoldCover(holdNote:SustainTrail):Void
  {
    if (!showNotesplash) return;
    if (!noteStyle.isHoldNoteCoverEnabled()) return;

    var cover:NoteHoldCover = this.constructNoteHoldCover();

    if (cover != null)
    {
      cover.holdNote = holdNote;
      holdNote.cover = cover;
      cover.visible = true;

      cover.playStart();

      var strumNote:StrumlineNote = getByDirection(holdNote.noteDirection);
      var strumOffsets:Array<Float> = noteStyle.getStrumlineOffsets();
      cover.x = this.x + getXPos(holdNote.noteDirection);
      cover.x += STRUMLINE_SIZE / 2;
      cover.x -= cover.width / 2;
      cover.x += noteStyle.getHoldCoverOffsets()[0] * cover.scale.x;
      cover.x += -12; // hardcoded adjustment, because we are evil.
      cover.x += strumNote.x - (this.x + getXPos(holdNote.noteDirection) + INITIAL_OFFSET + strumOffsets[0]);

      cover.y = this.y;
      cover.y += INITIAL_OFFSET;
      cover.y += STRUMLINE_SIZE / 2;
      cover.y += noteStyle.getHoldCoverOffsets()[1] * cover.scale.y;
      cover.y += -96; // hardcoded adjustment, because we are evil.
      cover.y += strumNote.y - (this.y + strumOffsets[1]);
    }
  }

  /**
   * Build a note sprite for a given note data.
   * @param note The note data to build the note sprite for.
   * @return The note sprite. Will recycle a note sprite from the pool if available for performance.
   */
  public function buildNoteSprite(note:SongNoteData):NoteSprite
  {
    var noteSprite:NoteSprite = constructNoteSprite();

    if (noteSprite != null)
    {
      // kind → 皮肤只解析一次，之后整局命中缓存。
      final info:NoteKindInfo = resolveKindStyle(note.kind);
      final noteKindStyle:NoteStyle = info.style;

      // ★ 快路径：池化复用的音符只要「皮肤没换 + 图集还活着」就不重建帧与动画。
      //   `NoteStyle.buildNoteSprite()` 里的 4 次 `addByPrefix` 每条都要扫一遍图集帧，
      //   一帧里同时生成七八颗音符时，这一步就是「箭头生成卡一下」的主要开销。
      if (noteSprite.appliedNoteStyleId != noteKindStyle.id || !noteSprite.hasUsableNoteFrames())
      {
        noteSprite.setupNoteGraphic(noteKindStyle);
        noteSprite.appliedNoteStyleId = noteKindStyle.id;
      }

      // 缩放一步算完。旧代码是 `scale.scale(...)` 在**当前值**上叠乘，靠每次重建
      // `setupNoteGraphic()` 把它重置成皮肤倍率来归零；跳过重建后再叠乘会一轮比一轮大，
      // 所以这里显式从皮肤倍率算起。
      var scaleX:Float = strumlineScale.x;
      var scaleY:Float = strumlineScale.y;
      #if mobile
      if (inArrowControlSchemeMode)
      {
        final amplification:Float = (FlxG.width / FlxG.height) / (FlxG.initialWidth / FlxG.initialHeight);
        scaleX -= ((FlxG.height / FlxG.width) * 0.2) * amplification;
        scaleY -= ((FlxG.height / FlxG.width) * 0.2) * amplification;
      }
      #end

      final noteScale:Float = noteKindStyle.getNoteScale();
      noteSprite.scale.set(noteScale * scaleX, noteScale * scaleY);
      noteSprite.updateHitbox();

      noteSprite.direction = note.getDirection();
      noteSprite.noteData = note;
      noteSprite.copyX = true;
      noteSprite.copyY = true;
      noteSprite.copyAlpha = true;
      noteSprite.multAlpha = 1.0;
      noteSprite.offsetX = 0;
      noteSprite.offsetY = 0;

      final lane:Int = note.getDirection() % KEY_COUNT;

      noteSprite.x = this.x;
      noteSprite.x += getXPos(DIRECTIONS[lane]);
      noteSprite.x -= (noteSprite.width - Strumline.STRUMLINE_SIZE) / 2; // Center it
      noteSprite.x -= NUDGE;
      // Psych skin（同一张图集、同一套缩放）直接跟 receptor 的 x；默认皮肤保留上面的居中算法。
      // 记下原始 x：之后每帧只叠加 receptor 被脚本搬动的位移量（见 updateNotes）。
      noteSprite.baseX = useReceptorXLayout ? this.x + strumBaseLocal[lane] : noteSprite.x;
      noteSprite.x = noteSprite.baseX;
      noteSprite.y = -9999;

      if (noteSprite.graphic != null) noteSprite.graphic.destroyOnNoUse = false;

      // 每次生成都写一遍（而不是「有 kind 才写」）：池化复用时光写有 kind 的，
      // 会让上一颗不计分音符的状态漏给下一颗普通音符。
      noteSprite.scoreable = info.scoreable;
    }

    return noteSprite;
  }

  /**
   * Build a hold note sprite for a given note data.
   * @param note The note data to build the hold note sprite for.
   * @return The hold note sprite. Will recycle a hold note sprite from the pool if available for performance.
   */
  public function buildHoldNoteSprite(note:SongNoteData):SustainTrail
  {
    var holdNoteSprite:SustainTrail = constructHoldNoteSprite();

    if (holdNoteSprite != null)
    {
      // 和 buildNoteSprite() 共用同一份 kind → 皮肤缓存。
      final info:NoteKindInfo = resolveKindStyle(note.kind);
      final noteKindStyle:NoteStyle = info.style;

      // `setupHoldNoteGraphic()` 内部会跳过还是同一张图的 `loadGraphic()`（见 SustainTrail），
      // 但尺寸/裁剪仍按这颗音符的长度重算，所以这里照常调用。
      holdNoteSprite.setupHoldNoteGraphic(noteKindStyle);

      holdNoteSprite.parentStrumline = this;
      holdNoteSprite.noteData = note;
      holdNoteSprite.strumTime = note.time;
      holdNoteSprite.noteDirection = note.getDirection();
      holdNoteSprite.fullSustainLength = note.length;
      holdNoteSprite.sustainLength = note.length;
      holdNoteSprite.missedNote = false;
      holdNoteSprite.hitNote = false;
      holdNoteSprite.visible = true;
      holdNoteSprite.alpha = 1.0;
      holdNoteSprite.copyAlpha = true;
      holdNoteSprite.multAlpha = 1.0;

      final holdLane:Int = note.getDirection() % KEY_COUNT;

      holdNoteSprite.x = this.x;
      holdNoteSprite.x += getXPos(DIRECTIONS[holdLane]);
      holdNoteSprite.x += STRUMLINE_SIZE / 2;
      holdNoteSprite.x -= holdNoteSprite.width / 2;
      // 同 buildNoteSprite：Psych skin 的长条也直接落在 receptor 的 x 上。
      holdNoteSprite.baseX = useReceptorXLayout ? this.x + strumBaseLocal[holdLane] : holdNoteSprite.x;
      holdNoteSprite.x = holdNoteSprite.baseX;
      holdNoteSprite.y = -9999;

      holdNoteSprite.graphic.destroyOnNoUse = false;

      holdNoteSprite.scoreable = info.scoreable;
    }

    return holdNoteSprite;
  }

  /**
   * 解析 `note.kind` 对应的皮肤与计分标记，结果按 kind 缓存。
   *
   * `noteStyle` 是 `final`，整局不会换；模组中途注册新 kind 的情况由 `NoteKindManager.initialize()`
   * 负责，那时调用方会重建 strumline。这里不需要失效逻辑。
   */
  function resolveKindStyle(kind:Null<String>):NoteKindInfo
  {
    final key:String = kind == null ? '' : kind;
    final cached:Null<NoteKindInfo> = kindStyleCache.get(key);
    if (cached != null) return cached;

    final noteKind:Null<NoteKind> = NoteKindManager.getNoteKind(kind);
    var style:Null<NoteStyle> = NoteKindManager.getNoteStyle(kind, this.noteStyle.id);
    if (style == null) style = NoteKindManager.getNoteStyle(kind, null);
    if (style == null) style = this.noteStyle;

    final info:NoteKindInfo = {
      style: style,
      scoreable: noteKind == null ? true : noteKind.scoreable
    };
    kindStyleCache.set(key, info);
    return info;
  }

  /**
   * Custom recycling behavior for note splashes.
   */
  function constructNoteSplash():NoteSplash
  {
    var result:NoteSplash = null;

    // If we haven't filled the pool yet...
    if (noteSplashes.length < noteSplashes.maxSize)
    {
      // Create a new note splash.
      result = new NoteSplash(noteStyle);
      this.noteSplashes.add(result);
    }
    else
    {
      // Else, find a note splash which is inactive so we can revive it.
      result = this.noteSplashes.getFirstAvailable();

      if (result != null)
      {
        result.revive();
      }
      else
      {
        // The note splash pool is full and all note splashes are active,
        // so we just pick one at random to destroy and restart.
        result = FlxG.random.getObject(this.noteSplashes.members);
      }
    }

    return result;
  }

  /**
   * Custom recycling behavior for note hold covers.
   */
  function constructNoteHoldCover():NoteHoldCover
  {
    var result:NoteHoldCover = null;

    // If we haven't filled the pool yet...
    if (noteHoldCovers.length < noteHoldCovers.maxSize)
    {
      // Create a new note hold cover.
      result = new NoteHoldCover(noteStyle);
      this.noteHoldCovers.add(result);
    }
    else
    {
      // Else, find a note splash which is inactive so we can revive it.
      result = this.noteHoldCovers.getFirstAvailable();

      if (result != null)
      {
        result.revive();
      }
      else
      {
        // The note hold cover pool is full and all note hold covers are active,
        // so we just pick one at random to destroy and restart.
        result = FlxG.random.getObject(this.noteHoldCovers.members);
      }
    }

    return result;
  }

  /**
   * Custom recycling behavior for note sprites.
   */
  function constructNoteSprite():NoteSprite
  {
    var result:NoteSprite = null;

    // Else, find a note which is inactive so we can revive it.
    result = this.notes.getFirstAvailable();

    if (result != null)
    {
      // Revive and reuse the note.
      result.revive();
    }
    else
    {
      // The note sprite pool is full and all note splashes are active.
      // We have to create a new note.
      result = new NoteSprite(noteStyle);
      this.notes.add(result);
    }

    return result;
  }

  /**
   * Custom recycling behavior for hold note sprites.
   */
  function constructHoldNoteSprite():SustainTrail
  {
    var result:SustainTrail = null;

    // Else, find a note which is inactive so we can revive it.
    result = this.holdNotes.getFirstAvailable();

    if (result != null)
    {
      // Revive and reuse the note.
      result.revive();
    }
    else
    {
      // The note sprite pool is full and all note splashes are active.
      // We have to create a new note.
      result = new SustainTrail(0, 0, noteStyle);
      this.holdNotes.add(result);
    }

    return result;
  }

  function getXPos(direction:NoteDirection):Float
  {
    var pos:Float = 0;
    #if mobile
    if (inArrowControlSchemeMode && isPlayer) pos = 35 * (FlxG.width / FlxG.height) / (FlxG.initialWidth / FlxG.initialHeight);
    #end
    return switch (direction)
    {
      case NoteDirection.LEFT: -pos * 2;
      case NoteDirection.DOWN:
        -(pos * 2) + (1 * Strumline.NOTE_SPACING) * (noteSpacingScale * strumlineScale.x);
      case NoteDirection.UP:
        pos + (2 * Strumline.NOTE_SPACING) * (noteSpacingScale * strumlineScale.x);
      case NoteDirection.RIGHT:
        pos + (3 * Strumline.NOTE_SPACING) * (noteSpacingScale * strumlineScale.x);
      default: -pos * 2;
    }
  }

  /**
   * Apply a small animation which moves the arrow down and fades it in.
   * Only plays at the start of Free Play songs.
   *
   * Note that modifying the offset of the whole strumline won't have the
   * @param arrow The arrow to animate.
   * @param index The index of the arrow in the strumline.
   */
  function fadeInArrow(index:Int, arrow:StrumlineNote):Void
  {
    arrow.y -= 10;
    arrow.alpha = 0.0;
    FlxTween.tween(arrow, {y: arrow.y + 10, alpha: 1}, 1, {ease: FlxEase.circOut, startDelay: 0.5 + (0.2 * index)});
  }

  /**
   * Apply a small animation which moves the arrow up and fades it out.
   * Used when the song ends in Freeplay mode.
   *
   * @param index The index of the arrow in the strumline.
   * @param arrow The arrow to animate.
   */
  public function fadeOutArrow(index:Int, arrow:StrumlineNote):Void
  {
    FlxTween.tween(arrow, {y: arrow.y - 10, alpha: 0}, 0.5, {ease: FlxEase.circIn});
  }

  /**
   * Play a fade in animation on all arrows in the strumline.
   * Used when starting a song in Freeplay mode.
   */
  public function fadeInArrows():Void
  {
    for (index => arrow in this.strumlineNotes.members.keyValueIterator())
    {
      fadeInArrow(index, arrow);
    }
  }

  /**
   * Play a fade out animation on all arrows in the strumline.
   * Used when ending a song in Freeplay mode.
   */
  public function fadeOutArrows():Void
  {
    for (index => arrow in this.strumlineNotes.members.keyValueIterator())
    {
      fadeOutArrow(index, arrow);
    }
  }

  /**
   * Compare two note data objects by their strumtime.
   * @param order The order to sort the notes in.
   * @param a The first note data object.
   * @param b The second note data object.
   * @return The comparison result, based on the time of the notes.
   */
  function compareNoteData(order:Int, a:SongNoteData, b:SongNoteData):Int
  {
    return FlxSort.byValues(order, a.time, b.time);
  }

  /**
   * Compare two note sprites by their strumtime.
   * @param order The order to sort the notes in.
   * @param a The first note sprite.
   * @param b The second note sprite.
   * @return The comparison result, based on the time of the notes.
   */
  function compareNoteSprites(order:Int, a:NoteSprite, b:NoteSprite):Int
  {
    return FlxSort.byValues(order, a?.strumTime, b?.strumTime);
  }

  /**
   * Compare two hold note sprites by their strumtime.
   * @param order The order to sort the notes in.
   * @param a The first hold note sprite.
   * @param b The second hold note sprite.
   * @return The comparison result, based on the time of the notes.
   */
  function compareHoldNoteSprites(order:Int, a:SustainTrail, b:SustainTrail):Int
  {
    return FlxSort.byValues(order, a?.strumTime, b?.strumTime);
  }

  /**
   * Find the minimum Y position of the strumline.
   * Ignores the background to ensure the strumline is positioned correctly.
   * @return The minimum Y position of the strumline.
   */
  override function findMinYHelper():Float
  {
    var value:Float = Math.POSITIVE_INFINITY;
    for (member in group.members)
    {
      if (member == null) continue;
      // SKIP THE BACKGROUND
      if (member == this.background) continue;

      var minY:Float;
      if (member.flixelType == SPRITEGROUP)
      {
        minY = (cast member : FlxSpriteGroup).findMinY();
      }
      else
      {
        minY = member.y;
      }

      if (minY < value) value = minY;
    }
    return value;
  }

  /**
   * Find the maximum Y position of the strumline.
   * Ignores the background to ensure the strumline is positioned correctly.
   * @return The maximum Y position of the strumline.
   */
  override function findMaxYHelper():Float
  {
    var value:Float = Math.NEGATIVE_INFINITY;
    for (member in group.members)
    {
      if (member == null) continue;
      // SKIP THE BACKGROUND
      if (member == this.background) continue;

      var maxY:Float;
      if (member.flixelType == SPRITEGROUP)
      {
        maxY = (cast member : FlxSpriteGroup).findMaxY();
      }
      else
      {
        maxY = member.y + member.height;
      }

      if (maxY > value) value = maxY;
    }
    return value;
  }
}

/** `buildNoteSprite()` / `buildHoldNoteSprite()` 共用的 kind 解析结果。 */
typedef NoteKindInfo =
{
  /** 这一种 note kind 用的皮肤。 */
  var style:NoteStyle;

  /** 是否计分（`NoteKind.scoreable`；没有 kind 时按普通音符计分）。 */
  var scoreable:Bool;
}
