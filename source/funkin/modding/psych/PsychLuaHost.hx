package funkin.modding.psych;

import flixel.FlxSprite;
import funkin.play.PlayState;
import funkin.play.character.BaseCharacter;

/**
 * The gameplay side of the Psych Lua API.
 *
 * `PsychLuaApi` never touches `PlayState` directly: everything it needs is behind this interface,
 * which `PlayState` implements. That keeps the script engine usable outside a song (mods can run
 * Lua on menus too) and keeps the mapping from Psych's names to V-Slice's objects in one place.
 */
interface PsychLuaHost
{
  /**
   * The running song, or `null` when no song is active.
   */
  public function playState():Null<PlayState>;

  /**
   * The character Psych calls `boyfriend`.
   */
  public function boyfriend():Null<BaseCharacter>;

  /**
   * The character Psych calls `dad` / `opponent`.
   */
  public function opponent():Null<BaseCharacter>;

  /**
   * The character Psych calls `gf`.
   */
  public function girlfriend():Null<BaseCharacter>;

  /**
   * Attach a sprite a script created.
   *
   * @param sprite The sprite.
   * @param inFront Whether it should draw over the characters.
   */
  public function addSprite(sprite:Null<FlxSprite>, inFront:Null<Bool>):Void;

  /**
   * Detach a sprite a script created.
   *
   * @param sprite The sprite.
   * @param destroy Whether to also destroy it.
   */
  public function removeSprite(sprite:Null<FlxSprite>, destroy:Null<Bool>):Void;

  /**
   * Set an explicit layer for a script sprite that survives stage re-layering.
   *
   * @return Whether the sprite is tracked by this host.
   */
  public function setSpriteOrder(sprite:FlxSprite, position:Int):Bool;

  /**
   * Re-sort the stage after a script changed something's z-index.
   */
  public function refreshStage():Void;

  /**
   * Re-layer the sprites scripts added, because the characters have now joined the stage.
   */
  public function retierSprites():Void;

  /**
   * Psych's `cameraSpeed`, applied to the camera's follow rate.
   */
  public function applyCameraSpeed(speed:Null<Float>):Void;

  /**
   * Set the game camera's zoom.
   */
  public function setCameraZoom(zoom:Null<Float>):Void;

  /**
   * Move the point the camera follows.
   */
  public function setCameraFollowPoint(x:Null<Float>, y:Null<Float>):Void;

  /**
   * Offset the point the camera follows.
   */
  public function addCameraFollowPoint(x:Null<Float>, y:Null<Float>):Void;

  /**
   * The player's health.
   */
  public function health():Float;

  public function setHealth(value:Null<Float>):Void;

  /**
   * The current position in the song, in milliseconds.
   */
  public function songPosition():Float;

  public function score():Float;

  public function setScore(value:Null<Float>):Void;

  public function addScore(value:Null<Float>):Void;

  /**
   * End the song early.
   */
  public function endSong():Void;

  /**
   * Restart the song's countdown (Psych's `startCountdown`).
   */
  public function startCountdown():Void;
}
