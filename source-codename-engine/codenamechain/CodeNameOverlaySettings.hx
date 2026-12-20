package codenamechain;

import codename.funkin.options.Options;
import general.objects.screen.MouseEffect;

/** Keeps the CNE Extra Setting in sync with the active backend. */
class CodeNameOverlaySettings
{
	public static function applyWatermarkScale(value:Float, persist:Bool = true):Void
	{
		value = Math.max(0, Math.min(5, value));
		Options.watermarkScale = value;

		if (persist) Options.save();
	}

	public static function applyMouseEffects(value:Bool):Void
	{
		MouseEffect.setUserEffectsEnabled(value);
	}
}
