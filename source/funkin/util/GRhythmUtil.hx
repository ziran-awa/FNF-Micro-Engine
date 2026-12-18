package funkin.util;

import funkin.play.notes.NoteSprite;
import funkin.play.notes.Strumline;
import funkin.Conductor;

/**
 * A structure to hold the hit window values.
 * @param start The start time of the hit window.
 * @param center The center time of the hit window.
 * @param end The end time of the hit window.
 */
typedef HitWindow =
{
  public var start:Float;
  public var center:Float;
  public var end:Float;
}

/**
 * A structure to hold the result of a hit window check for botplay.
 * @param botplayHit True if the note was hit by botplay.
 * @param cont True if the game should continue after the hit.
 */
typedef HitWindowRes =
{
  public var botplayHit:Bool;
  public var cont:Bool;
}

/**
 * GRhythmUtil
 * A utility class for processing hit windows, and calculating the y-position of notes.
 */
class GRhythmUtil
{
  /**
   * Mirror the note direction.
   * @param noteData The original note direction.
   * @return The mirrored note direction.
   */
  public static function mirrorNoteDirection(noteData:Int):Int
  {
    final MAX_KEY_VALUE:Int = (noteData < Strumline.KEY_COUNT ? Strumline.KEY_COUNT : Strumline.KEY_COUNT * 2);

    return (MAX_KEY_VALUE - 1) - (noteData % Strumline.KEY_COUNT);
  }

  /**
   * Get the current hit window for a note.
   * @param note The note to get the hit window for.
   * @return A HitWindow object containing the start, center, and end times of the hit window.
   */
  public static function getHitWindow(note:NoteSprite):HitWindow
  {
    return {
      start: note.strumTime - Constants.HIT_WINDOW_MS,
      center: note.strumTime,
      end: note.strumTime + Constants.HIT_WINDOW_MS
    };
  }

  /**
   * `processWindow()` 的复用结果。
   *
   * 每帧、每条 strumline 的每颗存活音符都要跑一次这里，旧实现一次分配**两个**匿名对象
   * （`getHitWindow()` 的窗口 + 返回值）。调用方都是当场读 `r.botplayHit` / `r.cont`，
   * 所以共用一份是安全的。
   *
   * ⚠ 不要把这个返回值存进字段跨帧持有 —— 下一次调用会覆盖它。
   */
  static var windowResult:HitWindowRes = {botplayHit: false, cont: false};

  /**
   * Process the hit window for a note.
   * @param note The note to process.
   * @param isControlled True if the note is controlled by the player, false otherwise.
   * @return A HitWindowRes object containing the result of the hit window check（复用对象，见上）。
   */
  public static function processWindow(note:NoteSprite, isControlled:Bool = true, ?inUseConductor:Conductor = null):HitWindowRes
  {
    if (inUseConductor == null) inUseConductor = Conductor.instance;

    final result:HitWindowRes = windowResult;
    result.botplayHit = false;
    result.cont = false;

    // 直接从 note.strumTime 算，借 `getHitWindow()` 会额外分配一个窗口对象。
    final strumTime:Float = note.strumTime;
    final windowStart:Float = strumTime - Constants.HIT_WINDOW_MS;
    final windowCenter:Float = strumTime;
    final windowEnd:Float = strumTime + Constants.HIT_WINDOW_MS;
    final songPosition:Float = inUseConductor.songPosition;

    if (note.hasMissed || note.hasBeenHit) return result;

    // Treat notes as not in window if they are greater or less than the hit window
    if (songPosition > windowEnd)
    {
      note.tooEarly = false;
      note.hasMissed = true;
      note.mayHit = false;
      if (note.holdNoteSprite != null) note.holdNoteSprite.missedNote = true;
      result.cont = true;
      return result;
    }

    // Check if we're not being controlled (ie, botplay/opponent)
    if (!isControlled && songPosition >= windowCenter)
    {
      result.botplayHit = true;
      result.cont = true;
      return result;
    }

    if (note.holdNoteSprite != null) note.holdNoteSprite.missedNote = false;

    result.cont = true;

    if (songPosition >= windowStart)
    {
      note.tooEarly = false;
      note.hasMissed = false;
      note.mayHit = true;
      return result;
    }

    note.tooEarly = true;
    note.mayHit = false;
    note.hasMissed = false;

    return result;
  }

  /**
   * Get the y-position of a note based on its strum time.
   * @param strumTime The strum time of the note.
   * @param scrollSpeed The scroll speed of the strumline.
   * @param downscroll Whether the strumline is in downscroll mode.
   * @param conductorInUse The conductor to use for calculating the y-position.
   * @return The y-position of the note.
   */
  public static function getNoteY(strumTime:Float, scrollSpeed:Float, downscroll:Bool = false, ?conductorInUse:Conductor = null):Float
  {
    if (conductorInUse == null) conductorInUse = Conductor.instance;
    return Constants.PIXELS_PER_MS * (conductorInUse.getTimeWithDelta() - strumTime) * scrollSpeed * (downscroll ? 1 : -1);
  }
}
