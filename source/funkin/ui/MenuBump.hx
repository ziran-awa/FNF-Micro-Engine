package funkin.ui;

import flixel.FlxG;
import flixel.math.FlxMath;
import funkin.Conductor;
import funkin.Preferences;
import funkin.audio.MusicLevel;

/**
 * The camera "breathing" shared by the music-driven menus (title, main menu, freeplay, story,
 * options, pause).
 *
 * Two things drive it, which is what makes it feel like it belongs to the song instead of a
 * metronome:
 *
 * - **BPM**: every beat adds a zoom pulse that decays exponentially, like `PlayState` does.
 *   Faster songs get smaller pulses so a 200 BPM track does not strobe.
 * - **Loudness**: the pulse is scaled by the measured level of the music (`MusicLevel`), and a
 *   small continuous offset follows the same level, so quiet verses barely move while choruses
 *   punch. When the PCM cannot be analysed the pulse falls back to pure BPM.
 *
 * The intensity preset still comes from the 「节拍跳动」 option; `0` turns the whole thing off.
 */
class MenuBump
{
  /**
   * Zoom added per beat for the three intensity levels (off / light / standard / strong).
   */
  static final INTENSITIES:Array<Float> = [0.0, 0.015, 0.03, 0.05];

  /**
   * BPM the per-beat pulse is tuned for; other tempos are scaled relative to it.
   */
  static final REFERENCE_BPM:Float = 150.0;

  /**
   * How much of the pulse survives one second (used as `pow(DECAY, elapsed)`).
   */
  static final DECAY:Float = 0.05;

  /**
   * Zoom the continuous loudness offset can add at full volume.
   */
  static final BREATHE_AMOUNT:Float = 0.008;

  /**
   * Hard ceiling so stacked pulses can never zoom the camera in absurdly far.
   */
  static final MAX_PULSE:Float = 0.09;

  static var _pulse:Float = 0.0;
  static var _breathe:Float = 0.0;

  /**
   * Called from `beatHit`: queues a zoom pulse sized by the current loudness and BPM.
   *
   * @param scale Scene level multiplier (story mode / options use `0.5`, most use `1`).
   * @param conductor The conductor driving this state's beats.
   */
  public static function beat(scale:Float, ?conductor:Null<Conductor>):Void
  {
    var level:Int = Preferences.menuBumpIntensity;
    if (level <= 0)
    {
      _pulse = 0.0;
      return;
    }
    if (level >= INTENSITIES.length) level = INTENSITIES.length - 1;

    var base:Float = INTENSITIES[level] * scale;

    // BPM: keep the visual energy even across tempos.
    var beatMs:Float = conductor == null ? 0.0 : conductor.beatLengthMs;
    var bpm:Float = beatMs > 0 ? 60000.0 / beatMs : REFERENCE_BPM;
    var bpmScale:Float = FlxMath.bound(REFERENCE_BPM / bpm, 0.55, 1.45);

    // Loudness: measured 0..1, or 1.0 when the audio could not be analysed.
    var musicLevel:Float = MusicLevel.current();
    var volumeScale:Float = musicLevel < 0 ? 1.0 : (0.35 + 0.65 * musicLevel);

    _pulse += base * bpmScale * volumeScale;
    if (_pulse > MAX_PULSE) _pulse = MAX_PULSE;
  }

  /**
   * Called from `update`: decays the pulse, follows the loudness and writes the camera zoom.
   *
   * @param elapsed Frame time in seconds.
   * @param baseZoom The zoom to settle back to.
   * @param scale Scene level multiplier, same value passed to `beat()`.
   */
  public static function update(elapsed:Float, baseZoom:Float, scale:Float):Void
  {
    var energy:Float = MusicLevel.update(FlxG.sound.music, elapsed);

    _pulse *= Math.pow(DECAY, elapsed);
    if (_pulse < 0.00001) _pulse = 0.0;

    // 档位为「关」时连呼吸也一起停掉，否则关掉开关还会看到镜头轻微起伏。
    var target:Float = (energy <= 0 || Preferences.menuBumpIntensity <= 0) ? 0.0 : energy * BREATHE_AMOUNT * scale;
    _breathe = target + (_breathe - target) * Math.exp(-elapsed * 8.0);

    FlxG.camera.zoom = baseZoom + _pulse + _breathe;
  }

  /**
   * Drops any leftover pulse, e.g. when leaving a menu or switching away from the music.
   */
  public static function reset():Void
  {
    _pulse = 0.0;
    _breathe = 0.0;
    MusicLevel.reset();
  }
}
