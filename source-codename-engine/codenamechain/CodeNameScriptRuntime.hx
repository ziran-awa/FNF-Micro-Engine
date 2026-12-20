package codenamechain;

#if CODENAME_ENGINE_COMPAT
/**
 * Retains runtime classes that CNE mods instantiate only through HScript.
 * Haxe does not compile an otherwise unreachable class merely because a script
 * contains its name, even with DCE disabled.
 */
class CodeNameScriptRuntime
{
	static final retainedClasses:Array<Class<Dynamic>> = [
		cast hxvlc.flixel.FlxVideo,
		cast hxvlc.flixel.FlxVideoSprite,
		cast flixel.addons.util.FlxSimplex
	];

	public static function init():Void
	{
		if (retainedClasses.length == 0)
			throw "CodeName script runtime registry was not generated";
	}
}
#end
