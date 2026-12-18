package funkin.modding.psych;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import funkin.Conductor;
import funkin.play.PlayState;
import funkin.play.character.BaseCharacter;
import funkin.util.Constants;

/**
 * Connects the Psych Lua API to a running `PlayState`.
 *
 * Psych scripts name the game's actors (`boyfriend`, `dad`, `gf`); V-Slice keeps them on the
 * current stage, so that lookup happens here rather than in the script engine.
 */
@:nullSafety
class PsychLuaPlayHost implements PsychLuaHost
{
  final playStateRef:PlayState;

  /**
   * Sprites a script added in front of the characters, oldest first.
   */
  final frontSprites:Array<FlxSprite> = [];

  /**
   * Sprites a script added behind the characters, oldest first.
   */
  final backSprites:Array<FlxSprite> = [];

  /**
   * Explicit Psych `setObjectOrder` values, reapplied after character layering.
   */
  final spriteOrderOverrides:Map<FlxSprite, Int> = new Map<FlxSprite, Int>();

  public function new(playStateRef:PlayState)
  {
    this.playStateRef = playStateRef;
  }

  public function playState():Null<PlayState>
  {
    return playStateRef;
  }

  public function boyfriend():Null<BaseCharacter>
  {
    var bf:Null<BaseCharacter> = playStateRef.currentStage?.getBoyfriend();
    if (bf != null) return bf;

    // On death GameOverSubState.create() pops bf off the stage with getBoyfriend(true) to play
    // `firstDeath`, while script onUpdate keeps ticking via onGameOverUpdate(). Without this
    // fallback every getProperty('boyfriend.…') resolves to nil, and the resulting Lua runtime
    // errors repeatedly crossing the LuaJIT C boundary tear down the stack (native crash, no log).
    return funkin.play.GameOverSubState.instance?.getBoyfriendCharacter();
  }

  public function opponent():Null<BaseCharacter>
  {
    return playStateRef.currentStage?.getDad();
  }

  public function girlfriend():Null<BaseCharacter>
  {
    return playStateRef.currentStage?.getGirlfriend();
  }

  /**
   * Attach a script's sprite so it draws, on the side of the characters Psych puts it on.
   *
   * Psych keeps the characters out of the stage's group: `addLuaSprite(tag)` inserts the sprite
   * into the stage, which is behind them, and `addLuaSprite(tag, true)` puts it on the PlayState,
   * which is in front. V-Slice keeps the characters *inside* the stage group, on their own layers
   * (Girlfriend 100, Dad 200, Boyfriend 300 on every stage the game ships, and the same again on a
   * Psych stage), so the two groups are expressed as the layers just outside the characters'.
   */
  public function addSprite(sprite:Null<FlxSprite>, inFront:Null<Bool>):Void
  {
    if (sprite == null) return;

    // While a script's custom substate is open (`openCustomSubstate`), Psych's
    // `LuaUtils.getTargetInstance()` routes every new sprite into that substate - the custom pause
    // screen builds itself this way. `removeLuaSprite` has to find it there too, so the front/back
    // bookkeeping is skipped on this path.
    if (PsychLuaManager.customSubstate != null && PsychLuaManager.customSubstate.parentState != null)
    {
      PsychLuaManager.customSubstate.add(sprite);
      return;
    }

    // Psych ignores a second `addLuaSprite` for a sprite that is already on stage, so that a
    // later call cannot quietly move a sprite to the other side of the characters.
    if (frontSprites.contains(sprite) || backSprites.contains(sprite)) return;

    // Adding to the stage hands the sprite the stage's cameras (`Stage.preAdd`), and those are
    // `null` - the default game camera - unless the stage overrode them. A script's
    // `setObjectCamera('flash', 'hud')` would be undone by that, and a Psych HUD sprite has to
    // stay on the HUD camera or it scrolls with the world, so the assignment is put back.
    var assignedCameras:Null<Array<FlxCamera>> = @:privateAccess sprite._cameras;

    var stage = playStateRef.currentStage;
    if (stage != null)
    {
      stage.add(sprite);
    }
    else
    {
      playStateRef.add(sprite);
    }

    if (assignedCameras != null) sprite.cameras = assignedCameras;

    if (inFront == true)
    {
      frontSprites.push(sprite);
    }
    else
    {
      backSprites.push(sprite);
    }

    applyLayers();
    refreshStage();
  }

  public function removeSprite(sprite:Null<FlxSprite>, destroy:Null<Bool>):Void
  {
    if (sprite == null) return;

    // A sprite routed into a script's custom substate (`openCustomSubstate`) lives there, not in
    // the stage; take it out of the substate instead. Its destroy is the caller's business.
    if (PsychLuaManager.customSubstate != null && PsychLuaManager.customSubstate.parentState != null)
    {
      PsychLuaManager.customSubstate.remove(sprite, destroy == true);
      return;
    }

    frontSprites.remove(sprite);
    backSprites.remove(sprite);
    spriteOrderOverrides.remove(sprite);

    playStateRef.currentStage?.remove(sprite, true);

    if (destroy != false)
    {
      sprite.kill();
      sprite.destroy();
    }

    applyLayers();
    refreshStage();
  }

  public function setSpriteOrder(sprite:FlxSprite, position:Int):Bool
  {
    if (!frontSprites.contains(sprite) && !backSprites.contains(sprite)) return false;

    spriteOrderOverrides.set(sprite, position);
    sprite.zIndex = position;
    refreshStage();
    return true;
  }

  /**
   * Put the sprites scripts added back on the right side of the characters.
   *
   * A stage script runs while the stage is being built, which is before `PlayState` puts the
   * characters on it, so the first pass only knows about the layers of whatever is already there.
   * The PlayState calls this again once the cast is on stage.
   */
  public function retierSprites():Void
  {
    if (frontSprites.length == 0 && backSprites.length == 0) return;

    applyLayers();
    refreshStage();
  }

  /**
   * Layer every tracked sprite just outside the characters' own layers.
   *
   * The characters span a range (Girlfriend behind Dad behind Boyfriend), so a sprite goes either
   * below all of them or above all of them - never between them, which is exactly what Psych's
   * groups give. Within a group the newest sprite draws over the older ones, matching how Psych
   * appends to the group, and a sprite that goes in front also clears the stage's own scenery
   * (an overlay or a flash is meant to cover the whole stage, not just the characters).
   */
  function applyLayers():Void
  {
    var lowestCharacter:Int = 0;
    var highest:Int = 0;
    var anyCharacter:Bool = false;

    for (character in [girlfriend(), opponent(), boyfriend()])
    {
      if (character == null) continue;

      var layer:Int = character.zIndex;
      if (!anyCharacter)
      {
        lowestCharacter = layer;
        highest = layer;
        anyCharacter = true;
        continue;
      }

      if (layer < lowestCharacter) lowestCharacter = layer;
      if (layer > highest) highest = layer;
    }

    var stage = playStateRef.currentStage;
    if (stage != null)
    {
      stage.forEachAlive(function(child:FlxSprite):Void
      {
        if (child == null) return;
        if (frontSprites.contains(child) || backSprites.contains(child)) return;

        if (child.zIndex > highest) highest = child.zIndex;
      });
    }

    // The oldest sprite of a group gets the lowest value, so the newest one - which Psych would
    // have appended last - draws on top. Sprite counts are tiny, so the shape of the arithmetic
    // matters more than the cost of redoing it.
    for (i in 0...backSprites.length)
    {
      backSprites[i].zIndex = lowestCharacter - backSprites.length + i;
    }

    for (i in 0...frontSprites.length)
    {
      frontSprites[i].zIndex = highest + 1 + i;
    }

    for (sprite => position in spriteOrderOverrides)
    {
      sprite.zIndex = position;
    }
  }

  public function refreshStage():Void
  {
    playStateRef.currentStage?.refresh();
  }

  public function applyCameraSpeed(speed:Null<Float>):Void
  {
    if (speed == null || speed <= 0) return;

    // Psych's `cameraSpeed` is how quickly the camera settles on its target. It is kept on the
    // PlayState as well as written here, because the update loop recomputes `followLerp` from it
    // every frame - writing the lerp alone would be overwritten on the next frame.
    playStateRef.psychCameraSpeed = speed;
    FlxG.camera.followLerp = Constants.DEFAULT_CAMERA_FOLLOW_RATE * speed * playStateRef.playbackRate;
  }

  public function setCameraZoom(zoom:Null<Float>):Void
  {
    if (zoom == null) return;
    FlxG.camera.zoom = zoom;
  }

  public function setCameraFollowPoint(x:Null<Float>, y:Null<Float>):Void
  {
    if (x == null || y == null) return;
    playStateRef.cameraFollowPoint.setPosition(x, y);
  }

  public function addCameraFollowPoint(x:Null<Float>, y:Null<Float>):Void
  {
    if (x == null || y == null) return;
    playStateRef.cameraFollowPoint.x += x;
    playStateRef.cameraFollowPoint.y += y;
  }

  public function health():Float
  {
    return playStateRef.health;
  }

  public function setHealth(value:Null<Float>):Void
  {
    if (value == null) return;
    playStateRef.health = value;
  }

  public function songPosition():Float
  {
    return Conductor.instance.songPosition;
  }

  public function score():Float
  {
    return playStateRef.songScore;
  }

  public function setScore(value:Null<Float>):Void
  {
    if (value == null) return;
    playStateRef.songScore = value;
  }

  public function addScore(value:Null<Float>):Void
  {
    if (value == null) return;
    playStateRef.songScore += value;
  }

  public function endSong():Void
  {
    playStateRef.endSong(true);
  }

  public function startCountdown():Void
  {
    playStateRef.startCountdown();
  }
}
