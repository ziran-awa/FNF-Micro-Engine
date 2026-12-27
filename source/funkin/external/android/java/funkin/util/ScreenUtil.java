package funkin.util;

import android.content.pm.ActivityInfo;
import android.graphics.Rect;
import android.os.Build;
import android.view.DisplayCutout;
import android.view.WindowInsets;

import java.util.List;

import org.haxe.extension.Extension;

public class ScreenUtil
{
	/**
	 * Switches the activity between portrait (settings UI) and the default sensor landscape.
	 * Called on the UI thread because Android requires orientation changes on the main looper.
	 */
	public static void setPortrait(final int portrait)
	{
		if (Extension.mainActivity == null) return;
		Extension.mainActivity.runOnUiThread(new Runnable()
		{
			@Override
			public void run()
			{
				try
				{
					Extension.mainActivity.setRequestedOrientation(portrait != 0
						? ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
						: ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
				}
				catch (Throwable t)
				{
				}
			}
		});
	}
	public static Rect[] getCutoutDimensions()
	{
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
		{
			if (Extension.mainActivity != null)
			{
				WindowInsets insets = Extension.mainActivity.getWindow().getDecorView().getRootWindowInsets();

				if (insets != null)
				{
					DisplayCutout cutout = insets.getDisplayCutout();

					if (cutout != null)
					{
						List<Rect> boundingRects = cutout.getBoundingRects();

						if (boundingRects != null && !boundingRects.isEmpty())
							return boundingRects.toArray(new Rect[0]);
					}
				}
			}
		}

		return new Rect[0];
	}
}
