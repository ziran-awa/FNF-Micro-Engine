package funkin.modding.psych;

import flixel.FlxG;
import flixel.FlxSubState;
import funkin.play.PlayState;

/**
 * The substate behind `openCustomSubstate(name, stopMusic)` - Psych's `CustomSubstate`.
 *
 * A song script opens it to replace the pause menu or to draw a full-screen overlay
 * (`hud.lua`'s custom pause). Everything the script makes while it is open is added here
 * (see `PsychLuaPlayHost.addSprite`), and the engine's callbacks route the lifetime:
 * `onCustomSubstateCreate(name)` / `onCustomSubstateUpdate(name, elapsed)` /
 * `onCustomSubstateDestroy(name)`.
 */
class PsychCustomSubstate extends FlxSubState
{
  /**
   * The tag the opening script passed; every `onCustomSubstate*` callback receives it.
   */
  public var substateName:String;

  /**
   * The PlayState that opened this substate; `FlxSubState` keeps its parent private, so track it
   * explicitly for `closeCustomSubstate`.
   */
  public var parentState:Null<PlayState>;

  public function new(name:String)
  {
    super();
    substateName = name;
    camera = FlxG.camera;
  }

  override public function create():Void
  {
    super.create();
    if (PsychLuaManager.CALLBACKS_ENABLED)
    {
      PsychLuaManager.call('onCustomSubstateCreate', [substateName]);
      // Psych's `onCustomSubstateCreatePost` runs once `super.create()` has built the substate
      // (`source-p/psychlua/CustomSubstate.hx:70`) - the pair exists so a script can either get in
      // before the state is set up or draw on top of it.
      PsychLuaManager.call('onCustomSubstateCreatePost', [substateName]);
    }
  }

  override public function update(elapsed:Float):Void
  {
    super.update(elapsed);
    if (PsychLuaManager.CALLBACKS_ENABLED)
    {
      PsychLuaManager.call('onCustomSubstateUpdate', [substateName, elapsed]);
      PsychLuaManager.call('onCustomSubstateUpdatePost', [substateName, elapsed]);
    }
  }

  override public function destroy():Void
  {
    if (PsychLuaManager.CALLBACKS_ENABLED) PsychLuaManager.call('onCustomSubstateDestroy', [substateName]);
    super.destroy();
  }
}
