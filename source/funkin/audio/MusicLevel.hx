package funkin.audio;

import flixel.math.FlxMath;
import flixel.sound.FlxSound;
import lime.media.AudioBuffer;
import lime.utils.Int16Array;

/**
 * Estimates a `0..1` "loudness" value from the music that is currently playing, so effects can
 * follow the actual energy of the song instead of only its BPM (the menu camera bop uses this).
 *
 * ### How it works
 * The decoded PCM of the song is sliced into ~1/60s blocks and the peak inside each block is
 * stored, producing a small envelope for the whole track. At runtime we only look up the block
 * that matches `FlxSound.time`, so the per-frame cost is a single array read.
 *
 * The envelope is built once per song, and because the blocks are *sampled* (a dozen reads per
 * block instead of walking every sample) building it costs well under a millisecond for a
 * multi-minute track. Values are normalised against the loudest block of the same song, which
 * keeps the effect consistent between quiet and loud masters.
 *
 * When the PCM cannot be read (streamed audio, 8-bit samples, ...) `update()` returns `-1` and
 * callers fall back to BPM-only behaviour.
 */
@:nullSafety
class MusicLevel
{
  /**
   * Envelope resolution, in points per second. 60 gives roughly one point per frame.
   */
  static final POINTS_PER_SECOND:Float = 60.0;

  /**
   * Number of samples probed inside each block to estimate its peak.
   */
  static final SAMPLES_PER_BLOCK:Int = 12;

  /**
   * Time constants for the smoothing. Rising edges use a shorter constant so the effect still
   * hits on the transient; falling edges are slower so it does not flicker between beats.
   */
  static final ATTACK_RATE:Float = 22.0;

  static final RELEASE_RATE:Float = 6.0;

  /**
   * Below this normalised value we treat the track as silent / unreadable.
   */
  static final SILENCE_FLOOR:Float = 0.02;

  static var _sound:Null<FlxSound> = null;
  static var _source:Dynamic = null;
  static var _envelope:Null<Array<Float>> = null;
  static var _pointsPerSecond:Float = 0.0;
  static var _smoothed:Float = 0.0;
  /** 上一次分析失败后隔多久再试（音频可能还没解码完）。 */
  static var _retryTimer:Float = 0.0;
  /** 失败提示只打一次，别每秒刷屏。 */
  static var _warned:Bool = false;

  /**
   * The loudness measured on the last `update()` call, or `-1` when it is not available.
   */
  public static function current():Float
  {
    return _envelope == null ? -1.0 : _smoothed;
  }

  /**
   * Samples the sound at its current playback position and advances the smoothing.
   *
   * @param sound The music to analyse, usually `FlxG.sound.music`.
   * @param elapsed Frame time in seconds.
   * @return The smoothed loudness in `0..1`, or `-1` when the audio could not be analysed.
   */
  public static function update(sound:Null<FlxSound>, elapsed:Float):Float
  {
    if (sound == null || !sound.playing)
    {
      _smoothed = 0.0;
      return _envelope == null ? -1.0 : 0.0;
    }

    if (sound != _sound || soundSource(sound) != _source)
    {
      attach(sound);
    }
    else if (_envelope == null)
    {
      // 上一次没读到 PCM：可能是音频还在解码，隔一秒再试一次（开销只有几个字段读取）。
      _retryTimer -= elapsed;
      if (_retryTimer <= 0) attach(sound);
    }

    var envelope:Null<Array<Float>> = _envelope;
    if (envelope == null) return -1.0;

    var index:Int = Std.int((sound.time / 1000.0) * _pointsPerSecond);
    if (index < 0) index = 0;
    if (index >= envelope.length) index = envelope.length - 1;

    var raw:Float = envelope[index];
    var rate:Float = raw > _smoothed ? ATTACK_RATE : RELEASE_RATE;
    _smoothed = raw + (_smoothed - raw) * Math.exp(-elapsed * rate);
    return _smoothed;
  }

  /**
   * Forgets the cached envelope, forcing the next `update()` to analyse the sound again.
   */
  public static function reset():Void
  {
    _sound = null;
    _source = null;
    _envelope = null;
    _pointsPerSecond = 0.0;
    _smoothed = 0.0;
    _retryTimer = 0.0;
    _warned = false;
  }

  static function attach(sound:FlxSound):Void
  {
    _sound = sound;
    _source = soundSource(sound);
    _envelope = null;
    _pointsPerSecond = 0.0;
    _smoothed = 0.0;
    _retryTimer = 1.0;

    var buffer:Null<AudioBuffer> = null;

    try
    {
      buffer = resolveBuffer(sound);
    }
    catch (e:Dynamic)
    {
      buffer = null;
    }

    if (buffer == null || buffer.data == null || buffer.channels <= 0 || buffer.sampleRate <= 0 || buffer.bitsPerSample != 16)
    {
      warnOnce('no decodable PCM for the current music; falling back to BPM-only.');
      return;
    }

    var blockFrames:Int = Std.int(buffer.sampleRate / POINTS_PER_SECOND);
    if (blockFrames < SAMPLES_PER_BLOCK) blockFrames = SAMPLES_PER_BLOCK;

    var envelope:Null<Array<Float>> = null;

    try
    {
      envelope = buildEnvelope(buffer, blockFrames);
    }
    catch (e:Dynamic)
    {
      warnOnce('failed to analyse the current music ($e); falling back to BPM-only.');
    }

    if (envelope == null) return;

    _envelope = envelope;
    _pointsPerSecond = buffer.sampleRate / blockFrames;
    trace('[MusicLevel] Analysed ${envelope.length} loudness points (${buffer.sampleRate} Hz, ${buffer.channels} ch).');
  }

  static function warnOnce(message:String):Void
  {
    if (_warned) return;
    _warned = true;
    trace('[MusicLevel] WARNING: $message');
  }

  /**
   * The `Sound` currently loaded into the given `FlxSound`, used to detect a track swap.
   */
  static function soundSource(sound:FlxSound):Dynamic
  {
    @:privateAccess
    return sound._sound;
  }

  /**
   * Resolves the decoded buffer behind a `FlxSound`, copying the two lookups the engine's own
   * waveform parser uses (a playing sound exposes it through its channel, an idle one does not).
   */
  static function resolveBuffer(sound:FlxSound):Null<AudioBuffer>
  {
    @:privateAccess
    var buffer:Null<AudioBuffer> = sound._channel?.__audioSource?.buffer;
    if (buffer != null) return buffer;

    @:privateAccess
    return sound._sound?.__buffer;
  }

  /**
   * Builds the per-block peak envelope, normalised so the loudest block of the song reads as 1.
   */
  static function buildEnvelope(buffer:AudioBuffer, blockFrames:Int):Null<Array<Float>>
  {
    var channels:Int = buffer.channels;
    var sampleRate:Int = buffer.sampleRate;

    // `data` is a byte view; reinterpret it as 16-bit samples the same way `WaveformDataParser`
    // does, so indexing yields signed sample values.
    var samples:Int16Array = cast buffer.data;
    var frames:Int = Std.int(buffer.data.length / 2 / channels);
    if (frames <= 0) return null;

    final MAX_SAMPLE:Float = 32768.0;

    var step:Int = Std.int(blockFrames / SAMPLES_PER_BLOCK);
    if (step < 1) step = 1;

    var blockCount:Int = Std.int(frames / blockFrames) + 1;
    var envelope:Array<Float> = [];

    var loudest:Float = 0.0;

    for (block in 0...blockCount)
    {
      var start:Int = block * blockFrames;
      var end:Int = start + blockFrames;
      if (end > frames) end = frames;

      var peak:Float = 0.0;
      var frame:Int = start;

      while (frame < end)
      {
        for (channel in 0...channels)
        {
          var value:Float = samples[frame * channels + channel];
          if (value < 0) value = -value;
          if (value > peak) peak = value;
        }
        frame += step;
      }

      var level:Float = peak / MAX_SAMPLE;
      envelope.push(level);
      if (level > loudest) loudest = level;
    }

    if (loudest < SILENCE_FLOOR) return null;

    var scale:Float = 1.0 / loudest;

    for (block in 0...envelope.length)
    {
      envelope[block] = FlxMath.bound(envelope[block] * scale, 0, 1);
    }

    return envelope;
  }
}
