package mobile.backend;

import lime.app.Application;

/**
 * Minimal compatibility shim for Codename's mobile system utility calls.
 */
class SUtil
{
	public static function showPopUp(message:String, caption:String):Void
	{
		var application = Application.current;
		if (application != null && application.window != null)
			application.window.alert(message, caption);
		else
			trace('$caption\n$message');
	}
}
