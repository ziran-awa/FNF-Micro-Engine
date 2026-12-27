package funkin.util;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.Settings;

import org.haxe.extension.Extension;

/**
 * 引导玩家授予「所有文件访问」权限，用于读取手机根目录 .Microengine 下的 Mod 与 Psych/CodeName 资源。
 * Haxe 侧在启动阶段调用 showPrompt() 后轮询 pollResult()：
 * 0 等待中，1 已授权，2 玩家取消或从设置页返回时仍未授权。
 */
public class StorageAccessHelper
{
    private static volatile int state = 0;
    private static volatile boolean openedSettings = false;
    private static volatile boolean leftActivity = false;

    public static boolean isActivityReady()
    {
        return Extension.mainActivity != null;
    }

    public static boolean hasAllFilesAccess()
    {
        if (Build.VERSION.SDK_INT >= 30)
        {
            try { return Environment.isExternalStorageManager(); } catch (Throwable t) { return false; }
        }
        return true;
    }

    public static int pollResult()
    {
        if (hasAllFilesAccess()) return 1;
        return state;
    }

    public static void showPrompt(final String title, final String message, final String positive, final String negative)
    {
        state = 0;
        openedSettings = false;
        leftActivity = false;
        final Activity activity = Extension.mainActivity;
        if (activity == null)
        {
            state = 2;
            return;
        }

        activity.runOnUiThread(new Runnable()
        {
            @Override
            public void run()
            {
                try
                {
                    AlertDialog.Builder builder = new AlertDialog.Builder(activity);
                    builder.setTitle(title);
                    builder.setMessage(message);
                    builder.setCancelable(false);
                    builder.setPositiveButton(positive, new DialogInterface.OnClickListener()
                    {
                        @Override
                        public void onClick(DialogInterface dialog, int which)
                        {
                            openedSettings = true;
                            openAllFilesSettings(activity);
                        }
                    });
                    builder.setNegativeButton(negative, new DialogInterface.OnClickListener()
                    {
                        @Override
                        public void onClick(DialogInterface dialog, int which)
                        {
                            state = 2;
                        }
                    });
                    builder.show();
                }
                catch (Throwable t)
                {
                    state = 2;
                }
            }
        });

        Thread watcher = new Thread(new Runnable()
        {
            @Override
            public void run()
            {
                final boolean[] focused = new boolean[1];
                while (state == 0)
                {
                    try
                    {
                        if (hasAllFilesAccess())
                        {
                            state = 1;
                            break;
                        }
                        if (openedSettings)
                        {
                            activity.runOnUiThread(new Runnable()
                            {
                                @Override
                                public void run()
                                {
                                    try { focused[0] = activity.hasWindowFocus(); } catch (Throwable t) { focused[0] = false; }
                                }
                            });
                            Thread.sleep(120);
                            if (!leftActivity)
                            {
                                if (!focused[0]) leftActivity = true;
                            }
                            else if (focused[0])
                            {
                                state = hasAllFilesAccess() ? 1 : 2;
                                break;
                            }
                        }
                        Thread.sleep(80);
                    }
                    catch (Throwable t)
                    {
                        state = 2;
                        break;
                    }
                }
            }
        });
        watcher.setDaemon(true);
        watcher.start();
    }

    private static void openAllFilesSettings(final Activity activity)
    {
        try
        {
            final Uri uri = Uri.parse("package:" + activity.getPackageName());
            Intent intent;
            if (Build.VERSION.SDK_INT >= 30)
            {
                intent = new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, uri);
            }
            else
            {
                intent = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, uri);
            }
            activity.startActivity(intent);
        }
        catch (Throwable t)
        {
            try
            {
                Intent fallback = new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION);
                activity.startActivity(fallback);
            }
            catch (Throwable t2)
            {
                state = 2;
            }
        }
    }
}
