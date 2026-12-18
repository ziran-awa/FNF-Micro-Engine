package funkin.modding;

import funkin.modding.psych.PsychLuaScript;

/**
 * Temporary probe which checks that `setProperty` works on a sprite made with `makeGraphic`.
 *
 * `backgroundfade.lua` creates a full-screen black sprite and then sets `black.alpha = 0`; if that
 * write does not take effect the sprite stays opaque and hides the whole stage.
 *
 * This class exists only while that behaviour is being verified.
 */
class PsychSetPropertyProbe
{
  public static function run():Void
  {
    #if sys
    // The exact sequence `backgroundfade.lua` uses.
    var source:String = '
function onCreatePost()
    makeLuaSprite("black", "", 640 * -0.5, 360 * -0.5)
    makeGraphic("black", 640 * 2, 360 * 2, "000000")
    setProperty("black.scale.x", 5)
    setProperty("black.scale.y", 5)
    addLuaSprite("black", false)
    print("alpha before = " .. tostring(getProperty("black.alpha")))
    setProperty("black.alpha", 0)
    print("alpha after  = " .. tostring(getProperty("black.alpha")))
end
';

    try
    {
      var script:PsychLuaScript = new PsychLuaScript('setprop.lua', source, 'probe');
      script.collectCallbacks(funkin.modding.psych.PsychLuaManager.KNOWN_CALLBACKS);
      trace('[SetProp] hasOnCreatePost=${script.has("onCreatePost")}');

      script.call('onCreatePost', []);

      var sprite = script.objects.getSprite('black');
      if (sprite == null)
      {
        trace('[SetProp] FAIL: sprite was not created');
      }
      else
      {
        trace('[SetProp] sprite alpha=${sprite.alpha} scale=${sprite.scale.x}x${sprite.scale.y} '
          + 'size=${sprite.width}x${sprite.height} visible=${sprite.visible}');
      }

      script.close();
    }
    catch (e:Dynamic)
    {
      trace('[SetProp] EXCEPTION: $e');
    }
    #end
  }
}
