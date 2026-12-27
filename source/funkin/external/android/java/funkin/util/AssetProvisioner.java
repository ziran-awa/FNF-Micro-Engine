package funkin.util;

import android.content.res.AssetManager;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;

import org.haxe.extension.Extension;

/**
 * Copies a bundled APK asset directory to the writable folder shared with mods.
 * Android cannot read APK assets through sys.FileSystem, so Psych / Codename source runtimes
 * need their assets extracted next to the player's mods folder on first launch.
 */
public class AssetProvisioner
{
    public static boolean copyAssetTree(String assetPath, String destPath)
    {
        if (Extension.mainActivity == null) return false;
        try
        {
            AssetManager manager = Extension.mainActivity.getAssets();
            return copyDirectory(manager, assetPath, new File(destPath));
        }
        catch (Throwable t)
        {
            return false;
        }
    }

    private static boolean copyDirectory(AssetManager manager, String assetPath, File destFile) throws IOException
    {
        String[] children = manager.list(assetPath);
        if (children == null || children.length == 0)
        {
            // AssetManager.list returns an empty array both for files and for empty directories.
            // Try to open the entry as a file first; if that fails it is an empty directory.
            try
            {
                File parent = destFile.getParentFile();
                if (parent != null && !parent.exists()) parent.mkdirs();
                InputStream in = manager.open(assetPath);
                try
                {
                    OutputStream out = new FileOutputStream(destFile);
                    try
                    {
                        byte[] buffer = new byte[65536];
                        int read;
                        while ((read = in.read(buffer)) > 0) out.write(buffer, 0, read);
                    }
                    finally
                    {
                        out.close();
                    }
                }
                finally
                {
                    in.close();
                }
                return true;
            }
            catch (IOException e)
            {
                return destFile.exists() || destFile.mkdirs();
            }
        }

        if (!destFile.exists() && !destFile.mkdirs()) return false;
        boolean ok = true;
        for (String child : children)
        {
            ok &= copyDirectory(manager, assetPath + "/" + child, new File(destFile, child));
        }
        return ok;
    }
}
