package flixel.addons.ui;

#if FLX_MOUSE
import openfl.display.Sprite;
import flixel.FlxG;
import flixel.input.mouse.FlxMouse;

/**
 * Compatibility adaptation of flixel-ui's FlxUIMouse for Flixel 6.1.x.
 * Flixel 6.1 uses `update()` instead of Codename's fork's `handleInput()`.
 */
class FlxUIMouse extends FlxMouse
{
	// Set this to STOP tracking the mouse position from actual mouse input
	public var updateGlobalScreenPosition:Bool = true;

	public function new(CursorContainer:Sprite)
	{
		super(CursorContainer);
	}

	override function update():Void
	{
		final oldRawX = _rawX;
		final oldRawY = _rawY;

		super.update();

		if (!updateGlobalScreenPosition)
		{
			_rawX = oldRawX;
			_rawY = oldRawY;
			updatePositions();
		}
	}
}
#end
