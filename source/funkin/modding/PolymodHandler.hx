package funkin.modding;

import polymod.fs.ZipFileSystem;
import StringTools;
import funkin.data.dialogue.ConversationRegistry;
import funkin.data.dialogue.DialogueBoxRegistry;
import funkin.data.dialogue.SpeakerRegistry;
import funkin.data.event.SongEventRegistry;
import funkin.data.story.level.LevelRegistry;
import funkin.data.notestyle.NoteStyleRegistry;
import funkin.play.notes.notekind.NoteKindManager;
import funkin.data.song.SongRegistry;
import funkin.data.freeplay.player.PlayerRegistry;
import funkin.data.freeplay.style.FreeplayStyleRegistry;
import funkin.data.stage.StageRegistry;
import funkin.data.stickers.StickerRegistry;
import funkin.data.freeplay.album.AlbumRegistry;
import funkin.modding.module.ModuleHandler;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.save.Save;
import funkin.util.FileUtil;
import funkin.util.macro.ClassMacro;
import polymod.backends.PolymodAssets.PolymodAssetType;
import polymod.format.ParseRules.TextFileFormat;
import polymod.Polymod;

/**
 * A class for interacting with Polymod, the atomic modding framework for Haxe.
 */
@:nullSafety
class PolymodHandler
{
  /**
   * The API version for the current version of the game. Since 0.5.0, we've just made this the game version!
   * Minor updates rarely impact mods but major versions sometimes do.
   */
  public static var API_VERSION(get, never):String;

  static function get_API_VERSION():String
  {
    return Constants.VERSION;
  }

  /**
   * The Semantic Versioning rule
   * Indicates which mods are compatible with this version of the game.
   * Using more complex rules allows mods from older compatible versions to stay functioning,
   * while preventing mods made for future versions from being installed.
   */
  public static final API_VERSION_RULE:String = '>=0.8.0 <0.9.0';

  /**
   * Where relative to the executable that mods are located.
   */
  static final MOD_FOLDER_RELATIVE:String =
    #if (REDIRECT_ASSETS_FOLDER && mac)
    // macOS 调试构建的 exe 在 .app 包内层级很深，仍重定向到仓库根的 example_mods。
    '../../../../../../../example_mods'
    #elseif REDIRECT_ASSETS_FOLDER
    // 桌面端调试构建：core assets 仍靠 REDIRECT 指向仓库根 `assets/`（bin 没拷贝资源），
    // 但模组目录改回 exe 同级的 `mods/`，与 release 一致，这样玩家放在 bin/mods 里的
    // 真实模组（如 Pibby Rescript）在调试构建里也能加载，便于原地复现 mod 相关崩溃。
    'mods'
    #else
    'mods'
    #end;

  static final CORE_FOLDER:Null<String> =
    #if (REDIRECT_ASSETS_FOLDER && mac)
    '../../../../../../../assets'
    #elseif REDIRECT_ASSETS_FOLDER
    '../../../../assets'
    #else
    null
    #end;

  /**
   * The folder mods are loaded from.
   *
   * On desktop this is `MOD_FOLDER_RELATIVE` (a path relative to the executable, which is also
   * the working directory). **On Android it has to be absolute and probed**, because:
   *
   * - The working directory there is whatever `Main.main()` managed to `chdir` into. That call
   *   uses `Context.getExternalFilesDir()`, which runs before the SDL activity is fully up and
   *   can come back empty — `Sys.setCwd('')` then leaves the process in a directory it cannot
   *   write to (`/`), so `sys.FileSystem.createDirectory('mods')` throws
   *   `Could not create directory:mods` from the preload step and kills the boot before the title
   *   screen. That is the "加载模组时闪退" crash, and it happens with zero mods installed.
   * - `lime.system.System.documentsDirectory` is **not** usable here: lime hard-codes it to
   *   `/mnt/sdcard/Documents` on Android, which modern Android does not let the app write to.
   *
   * So the candidates are tried in order and the first one that can actually be created wins:
   * 1. the app's external files dir (`Android/data/<package>/files`) — reachable over USB;
   * 2. `applicationStorageDirectory` (`SDL_GetPrefPath`, always writable, private);
   * 3. the relative folder, last resort.
   *
   * The result is cached, because Polymod asks for it several times and the probe writes to disk.
   *
   * Exposed so that code which has to read a mod's files directly (rather than through
   * Polymod's virtual filesystem) can locate them, for example `PsychModHandler` reading
   * a Psych mod's `weeks/` folder.
   *
   * @return The mod folder path. Absolute on Android, relative to the executable elsewhere.
   */
  public static function getModFolder():String
  {
    #if android
    var cached:Null<String> = _androidModFolder;
    if (cached != null) return cached;

    _androidModFolder = resolveAndroidModFolder();
    return _androidModFolder;
    #else
    return MOD_FOLDER_RELATIVE;
    #end
  }

  #if android
  static var _androidModFolder:Null<String> = null;

  /**
   * 安卓上玩家放置 mod 的目录名（位于手机存储根目录）。
   *
   * 放在根目录而不是 `Android/data/<包名>/files` 是刻意的：卸载游戏、换安装包都不会把 mod
   * 带走，玩家也能用任意文件管理器直接丢文件夹进去，不用连数据线。
   */
  public static final ANDROID_MOD_FOLDER_NAME:String = '.Microengine';

  /** 根目录下 mod 目录的完整路径，无论它此刻是否可写。 */
  public static function androidRootModFolder():String
  {
    #if android
    var storage:String = '';
    try
    {
      storage = extension.androidtools.os.Environment.getExternalStorageDirectory();
    }
    catch (e:Dynamic)
    {
      storage = '';
    }

    if (storage == null || storage.length == 0) storage = '/storage/emulated/0';

    return trimTrailingSlash(storage) + '/' + ANDROID_MOD_FOLDER_NAME + '/mods';
    #else
    return MOD_FOLDER_RELATIVE;
    #end
  }

  /**
   * 安卓 11+ 的「所有文件访问」是否已授予。
   *
   * 目标 SDK 是 35，分区存储会拦掉对 `/storage/emulated/0` 的读写；没有这个权限，根目录里的
   * mod 目录既建不出来也读不到。
   */
  public static function hasRootStorageAccess():Bool
  {
    #if android
    try
    {
      return extension.androidtools.os.Environment.isExternalStorageManager();
    }
    catch (e:Dynamic)
    {
      return false;
    }
    #else
    return true;
    #end
  }

  /**
   * 跳到系统的「所有文件访问」授权页，让玩家手动给本应用开权限。
   *
   * 刻意不自动弹：这个页会切走整个游戏，启动时自动跳会被当成闪退。由 mod 菜单里的按钮调用。
   */
  public static function requestRootStorageAccess():Void
  {
    #if android
    try
    {
      extension.androidtools.Settings.requestSetting('android.settings.MANAGE_ALL_FILES_ACCESS_PERMISSION');
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PolymodHandler] Could not open the All Files Access settings: $e');
    }
    #end
  }

  /**
   * 选一个能真正写入的 mod 根目录并记住它。
   *
   * 优先级：
   * 1. `/storage/emulated/0/.Microengine/mods` —— 玩家可见的根目录（需要「所有文件访问」）；
   * 2. `Android/data/<包名>/files/mods` —— 分区存储下始终可写，USB 可见；
   * 3. `applicationStorageDirectory/mods` —— 私有目录，最后的兜底。
   *
   * 探测不只是 `isDirectory`：分区存储下目录可能"存在但不可写"，那样 modsList.txt 写不进去，
   * 后面的同步逻辑会一直重试。所以这里真的写一个临时文件再删掉。
   *
   * @see getModFolder
   */
  static function resolveAndroidModFolder():String
  {
    var candidates:Array<String> = [androidRootModFolder()];

    // Same directory `Main.main()` tries to chdir into, so the player finds mods in one place.
    var external:String = '';
    try
    {
      external = extension.androidtools.content.Context.getExternalFilesDir();
    }
    catch (e:Dynamic)
    {
      external = '';
    }
    if (external != null && external.length > 0) candidates.push(trimTrailingSlash(external) + '/mods');

    var appStorage:String = '';
    try
    {
      appStorage = lime.system.System.applicationStorageDirectory;
    }
    catch (e:Dynamic)
    {
      appStorage = '';
    }
    if (appStorage != null && appStorage.length > 0) candidates.push(trimTrailingSlash(appStorage) + '/mods');

    for (path in candidates)
    {
      if (!probeWritable(path)) continue;

      trace('[PolymodHandler] Using the mods folder "$path".');
      if (path != candidates[0])
      {
        trace(' WARNING '.warning() + '[PolymodHandler] Root mods folder "${candidates[0]}" is not writable; '
          + 'grant 「All files access」 to read mods from there.');
      }
      return path;
    }

    trace(' WARNING '.warning() + '[PolymodHandler] Found no writable mods folder, mods are disabled.');
    return MOD_FOLDER_RELATIVE;
  }

  /**
   * 建目录 + 落一个探针文件，确认这个路径真的能写。
   */
  static function probeWritable(path:String):Bool
  {
    try
    {
      if (!sys.FileSystem.exists(path)) sys.FileSystem.createDirectory(path);
      if (!sys.FileSystem.isDirectory(path)) return false;

      var probe:String = trimTrailingSlash(path) + '/.write_probe';
      sys.io.File.saveContent(probe, 'ok');
      sys.FileSystem.deleteFile(probe);
      return true;
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PolymodHandler] "$path" is not writable: $e');
      return false;
    }
  }

  static inline function trimTrailingSlash(path:String):String
  {
    var result:String = path;
    while (result.length > 1 && (StringTools.endsWith(result, '/') || StringTools.endsWith(result, '\\')))
    {
      result = result.substr(0, result.length - 1);
    }
    return result;
  }
  #end

  /**
   * Whether {@link getModFolder} already is an absolute path, in which case callers must not
   * join it onto a base directory.
   */
  public static inline function isModFolderAbsolute():Bool
  {
    #if android
    return true;
    #else
    return false;
    #end
  }

  /**
   * Populated with the directories of mods once they're successfully loaded.
   */
  public static var loadedModDirs:Array<String> = [];

  /**
   * Populated with the IDs of mods once they're successfully loaded.
   */
  public static var loadedModIds:Array<String> = [];

  // Use SysZipFileSystem on native and MemoryZipFilesystem on web.
  static var modFileSystem:Null<ZipFileSystem> = null;

  /**
   * If the mods folder doesn't exist, create it.
   *
   * **Never throws.** `sys.FileSystem.createDirectory()` raises
   * `Could not create directory:<path>` when the target is not writable, and this runs from the
   * boot sequence (`FunkinPreloader` → `loadEnabledMods`), so an exception here kills the game
   * before the title screen. A mod folder that cannot be created only means "no mods", which the
   * rest of the pipeline already handles.
   */
  public static function createModRoot():Void
  {
    var root:String = getModFolder();

    try
    {
      if (FileUtil.directoryExists(root)) return;
      FileUtil.createDirIfNotExists(root);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[PolymodHandler] Could not create the mods folder "$root": $e');
    }
  }

  /**
   * Loads the game with ALL mods enabled with Polymod.
   *
   * "All" means every mod `ModRegistry` can classify, i.e. every folder Polymod is able to load
   * (V-Slice mods, plus Psych mods once their metadata exists).
   */
  public static function loadAllMods():Void
  {
    #if sys
    // Create the mod root if it doesn't exist.
    createModRoot();
    #end

    ModRegistry.refresh();
    // Psych mods have no `_polymod_meta.json` of their own; Polymod refuses folders without one,
    // so give them one before asking Polymod to load the folder.
    ModRegistry.ensureVSliceMetadata();

    trace('Initializing Polymod (using all mods)...');
    loadModsByDir(ModRegistry.loadableDirs());
  }

  /**
   * Loads the game with configured mods enabled with Polymod.
   *
   * The installed/format listing and the enable/disable rules both come from `ModRegistry`, which
   * is the single place the `mods/` folder is read. That keeps this list and the Psych handler's
   * list in agreement: a mod the player switched off is not loaded here, so its assets cannot
   * shadow a V-Slice mod's, and `PsychModHandler.scan()` skips it for the same reason.
   *
   * If the player has never used the mods menu to configure their mod list, every installed mod is
   * loaded instead, which preserves the behavior of older builds.
   */
  public static function loadEnabledMods():Void
  {
    #if sys
    // Create the mod root if it doesn't exist.
    createModRoot();
    #end

    final started:Float = haxe.Timer.stamp();

    ModRegistry.refresh();
    // Bring the save and `mods/modsList.txt` into agreement before deciding what to load: a mods
    // folder carried over from Psych Engine keeps its enable flags and load order, and a mod
    // dropped in after the last launch is enabled instead of silently staying off.
    ModRegistry.syncFromModsList();

    var dirs:Array<String> = ModRegistry.enabledLoadableDirs();

    // 只给即将加载的 mod 补元数据，不遍历整张已装列表。
    ModRegistry.ensureVSliceMetadata(dirs);

    // "Nothing to load" has three very different causes, and the log line is the only clue a user
    // has when reporting "mods do not show up", so say which one it is.
    if (dirs.length == 0)
    {
      var installed:Array<String> = ModRegistry.installedDirs();
      if (installed.length == 0)
      {
        trace('[PolymodHandler] No mods installed in "${getModFolder()}", nothing to load.');
      }
      else
      {
        trace('[PolymodHandler] ${installed.length} mod(s) installed but none enabled, loading no mods.');
      }
    }
    else
    {
      trace('[PolymodHandler] Loading ${dirs.length} mod(s): $dirs');
    }

    trace('[PolymodHandler] Mod scan took ${Std.int((haxe.Timer.stamp() - started) * 1000)}ms.');

    loadModsByDir(dirs);
  }

  /**
   * Scan the installed mods for Psych Engine content (`pack.json` + `weeks/`).
   *
   * Psych mods share the same `mods/` folder as V-Slice mods and are told apart by their
   * metadata file, so this has to run after Polymod has finished scanning.
   */
  /**
   * 补齐 Polymod 会重定向、但构建里可能不存在的核心资源目录。
   *
   * Polymod 为 `videos` 这类核心库调用 `ModAssetLibrary.initRedirectPath("../../../../assets/videos")`，
   * 目录缺失就抛错。空目录足以让重定向建立成功，不影响任何加载逻辑。
   */
  static function ensureCoreAssetFolders():Void
  {
    #if sys
    // 两个路径都要补：
    // - `assets/videos`：当前工作目录（exe 旁边的 bin/assets）；
    // - `../../../../assets/videos`：Polymod 字面写死的重定向目标，从 `bin/assets` 往上四层
    //   即仓库根 `assets/videos`。上一版只建了前者，所以报错依旧 —— 它要的是后者。
    for (folder in ['assets/videos', '../../../../assets/videos'])
    {
      try
      {
        if (!sys.FileSystem.exists(folder)) sys.FileSystem.createDirectory(folder);
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + '[PolymodHandler] Could not create "$folder": $e');
      }
    }
    #end
  }

  public static function scanPsychMods():Void
  {
    #if sys
    PsychModHandler.scan();
    // MicroMod 是第三种独立格式（识别标志 `project.json`），紧跟 Psych 扫描之后识别。
    // 两者互斥；放在同一入口，保证无论从哪个调用点进来都会执行。
    funkin.modding.micromod.MicroModHandler.scan();
    #end
  }

  /**
   * Loads the game without any mods enabled with Polymod.
   */
  public static function loadNoMods():Void
  {
    #if sys
    // Create the mod root if it doesn't exist.
    createModRoot();
    #end
    // We still need to configure the debug print calls etc.
    trace('Initializing Polymod (using no mods)...');
    loadModsByDir([]);
  }

  /**
   * Load all the mods with the directories they're in.
   * @param dirs The ORDERED list of mod ids to load.
   */
  public static function loadModsByDir(dirs:Array<String>):Void
  {
    // A reload (hot reload from the mods menu) must not re-report the previous pass' problems.
    PolymodErrorHandler.clearIssues();

    if (dirs.length == 0)
    {
      trace('You attempted to load zero mods.');
    }
    else
    {
      trace('Attempting to load ${dirs.length} mods...');
    }

    buildImports();

    if (modFileSystem == null) modFileSystem = buildFileSystem();

    // Polymod 的 `LimeCoreLibrary` 会把 `videos` 资源库重定向到 `assets/videos`，
    // 而 `initRedirectPath` 在目录不存在时**直接抛错**（每个启动周期刷一屏堆栈）。
    // 不带视频的构建里这个目录本来就不存在，所以在这里补一个空目录让它解析成功。
    ensureCoreAssetFolders();

    var loadedModList:Array<ModMetadata> = polymod.Polymod.init({
      // Root directory for all mods.
      modRoot: getModFolder(),
      // The directories for one or more mods to load.
      dirs: dirs,
      // Framework being used to load assets.
      framework: OPENFL,
      // The current version of our API.
      apiVersionRule: API_VERSION_RULE,
      // Call this function any time an error occurs.
      errorCallback: PolymodErrorHandler.onPolymodError,
      // Enforce semantic version patterns for each mod.
      // modVersions: null,
      // A map telling Polymod what the asset type is for unfamiliar file extensions.
      // extensionMap: [],

      customFilesystem: modFileSystem,

      frameworkParams: buildFrameworkParams(),

      // List of filenames to ignore in mods. Use the default list to ignore the metadata file, etc.
      ignoredFiles: buildIgnoreList(),

      // Parsing rules for various data formats.
      parseRules: buildParseRules(),

      skipDependencyErrors: true,

      // Parse hxc files and register the scripted classes in them.
      useScriptedClasses: true,
      loadScriptsAsync: #if html5 true #else false #end,
    });

    if (loadedModList == null)
    {
      trace('An error occurred! Failed when loading mods!');
    }
    else
    {
      if (loadedModList.length == 0)
      {
        trace('Mod loading complete. We loaded no mods / ${dirs.length} mods.');
      }
      else
      {
        trace('Mod loading complete. We loaded ${loadedModList.length} / ${dirs.length} mods.');
      }
    }

    loadedModIds = [];
    loadedModDirs = [];
    // `init()` returns null when loading failed outright; iterating it would throw on cpp.
    if (loadedModList != null)
    {
      for (mod in loadedModList)
      {
        trace(' * ${mod.title} v${mod.modVersion} [${mod.id}]');
        loadedModDirs.push(mod.dirName);
        loadedModIds.push(mod.id);
      }
    }

    #if FEATURE_DEBUG_FUNCTIONS
    var fileList:Array<String> = Polymod.listModFiles(PolymodAssetType.IMAGE);
    trace('Installed mods have replaced ${fileList.length} images.');
    for (item in fileList)
    {
      trace(' * $item');
    }

    fileList = Polymod.listModFiles(PolymodAssetType.TEXT);
    trace('Installed mods have added/replaced ${fileList.length} text files.');
    for (item in fileList)
    {
      trace(' * $item');
    }

    fileList = Polymod.listModFiles(PolymodAssetType.AUDIO_MUSIC);
    trace('Installed mods have replaced ${fileList.length} music files.');
    for (item in fileList)
    {
      trace(' * $item');
    }

    fileList = Polymod.listModFiles(PolymodAssetType.AUDIO_SOUND);
    trace('Installed mods have replaced ${fileList.length} sound files.');
    for (item in fileList)
    {
      trace(' * $item');
    }

    fileList = Polymod.listModFiles(PolymodAssetType.AUDIO_GENERIC);
    trace('Installed mods have replaced ${fileList.length} generic audio files.');
    for (item in fileList)
    {
      trace(' * $item');
    }
    #end

    // 一次汇报：所有问题汇总成一条通知，而不是每个错误弹一次阻塞式对话框。
    // 这一步通常发生在启动流程里（早于 FlxGame），通知会先排队，等标题页出现再显示。
    PolymodErrorHandler.reportToUser(loadedModList == null ? 0 : loadedModList.length, dirs.length);
  }

  static function buildFileSystem():polymod.fs.ZipFileSystem
  {
    polymod.Polymod.onError = PolymodErrorHandler.onPolymodError;
    return new ZipFileSystem({
      modRoot: getModFolder(),
      autoScan: true
    });
  }

  static function buildImports():Void
  {
    // Add default imports for common classes.
    static final DEFAULT_IMPORTS:Array<Class<Dynamic>> = [funkin.Assets, funkin.Paths, funkin.Preferences, funkin.util.Constants, flixel.FlxG];

    for (cls in DEFAULT_IMPORTS)
    {
      Polymod.addDefaultImport(cls);
    }

    // `lime.utils.Assets` literally just has a private `resolveClass` function for some reason? so we replace it with our own.
    Polymod.addImportAlias('lime.utils.Assets', funkin.Assets);
    Polymod.addImportAlias('openfl.utils.Assets', funkin.Assets);

    // Backward compatibility for certain scripted classes outside `funkin.modding.base`.
    Polymod.addImportAlias('funkin.modding.base.ScriptedFunkinSprite', funkin.graphics.ScriptedFunkinSprite);
    Polymod.addImportAlias('funkin.modding.base.ScriptedMusicBeatState', funkin.ui.ScriptedMusicBeatState);
    Polymod.addImportAlias('funkin.modding.base.ScriptedMusicBeatSubState', funkin.ui.ScriptedMusicBeatSubState);

    // Backward compatibility for some classes that moved.
    Polymod.addImportAlias('funkin.data.dialogue.conversation.ConversationRegistry', funkin.data.dialogue.ConversationRegistry);
    Polymod.addImportAlias('funkin.data.dialogue.dialoguebox.DialogueBoxRegistry', funkin.data.dialogue.DialogueBoxRegistry);
    Polymod.addImportAlias('funkin.data.dialogue.speaker.SpeakerRegistry', funkin.data.dialogue.SpeakerRegistry);
    Polymod.addImportAlias('funkin.play.character.CharacterDataParser', funkin.data.character.CharacterData.CharacterDataParser);
    Polymod.addImportAlias('funkin.play.character.CharacterData.CharacterDataParser', funkin.data.character.CharacterData.CharacterDataParser);

    // `FlxAtlasSprite` was merged into `FunkinSprite` and then removed.
    // We add the import alias here so mods don't error out as much.
    Polymod.addImportAlias('funkin.graphics.adobeanimate.FlxAtlasSprite', funkin.graphics.FunkinSprite);
    Polymod.addImportAlias('funkin.modding.base.ScriptedFlxAtlasSprite', funkin.graphics.ScriptedFunkinSprite);

    // `funkin.util.FileUtil` has unrestricted access to the file system.
    Polymod.addImportAlias('funkin.util.FileUtil', funkin.util.FileUtilSandboxed);

    Polymod.addImportAlias('funkin.api.discord.DiscordClient', funkin.api.discord.DiscordClient.DiscordClientSandboxed);

    // Add blacklisting for prohibited classes and packages.

    // `Sys`
    // Sys.command() can run malicious processes
    Polymod.blacklistImport('Sys');

    // `Reflect`
    // Reflect.callMethod() can access blacklisted packages, but some functions are whitelisted
    Polymod.addImportAlias('Reflect', funkin.util.ReflectUtil);

    // `Type`
    // Type.createInstance(Type.resolveClass()) can access blacklisted packages, but some functions are whitelisted
    Polymod.addImportAlias('Type', funkin.util.ReflectUtil);

    // `cpp.Lib`
    // Lib.load() can load malicious DLLs
    Polymod.blacklistImport('cpp.Lib');

    // `haxe.Unserializer`
    // Unserializer.DEFAULT_RESOLVER.resolveClass() can access blacklisted packages
    Polymod.blacklistImport('haxe.Unserializer');

    // `lime.utils.AssetLibrary`
    // If you create your own library using a manifest, AssetLibrary.__fromManifest() can access blacklisted packages apparently.
    Polymod.blacklistImport('lime.utils.AssetLibrary');

    // Disable access to In-App Reviews Util
    Polymod.blacklistImport('funkin.mobile.util.InAppReviewUtil');

    // Disable access to AndroidTools Extension
    for (cls in ClassMacro.listClassesInPackage('extension.androidtools'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // Disable access to Haptics Extension
    for (cls in ClassMacro.listClassesInPackage('extension.haptics'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // Disable access to IARCore Extension
    for (cls in ClassMacro.listClassesInPackage('extension.iarcore'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // Disable access to WebViewCore Extension
    for (cls in ClassMacro.listClassesInPackage('extension.webviewcore'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // `lime.system.CFFI`
    // Can load and execute compiled binaries.
    Polymod.blacklistImport('lime.system.CFFI');

    // `lime.system.JNI`
    // Can load and execute compiled binaries.
    Polymod.blacklistImport('lime.system.JNI');

    // `lime.system.System`
    // System.load() can load malicious DLLs
    Polymod.blacklistImport('lime.system.System');

    // `lime.utils.Assets`
    // Literally just has a private `resolveClass` function for some reason?
    Polymod.blacklistImport('lime.utils.Assets');
    Polymod.blacklistImport('openfl.utils.Assets');
    Polymod.blacklistImport('openfl.Lib');
    Polymod.blacklistImport('openfl.system.ApplicationDomain');
    Polymod.blacklistImport('openfl.net.SharedObject');

    // `openfl.desktop.NativeProcess`
    // Can load native processes on the host operating system.
    Polymod.blacklistImport('openfl.desktop.NativeProcess');

    // `flixel.util.FlxSave`
    // resolveFlixelClasses() can access blacklisted packages
    Polymod.blacklistStaticFields(flixel.util.FlxSave, ['resolveFlixelClasses']);
    // Disallow direct manipulation of save data.
    Polymod.blacklistStaticFields(flixel.FlxG, ['save']);

    // `haxe.Unserializer`
    // Just to be double-sure, lets blacklist some fields of the Unserializer to make it harder to use if you DO get one.
    Polymod.blacklistStaticFields(haxe.Unserializer, ['run']);
    Polymod.blacklistInstanceFields(haxe.Unserializer, ['unserialize']);

    // `funkin.save.Save`
    // Direct access to save data is important for scripts (like checking unlocks),
    // but we don't want scripts to be able to perform operations like writing scores.
    Polymod.blacklistInstanceFields(funkin.save.Save, [ // No direct field access
      'data', // LMFAO definitely not
      'clearData', // No score manipulation please
      'setLevelScore', 'setSongScore', 'applySongRank']);

    // `openfl.filesystem.FileStream`, `openfl.net.Socket`, `openfl.utils.ByteArray.ByteArrayData`
    // Returns `Unseralizer.run` if encoded in HXSF format, though it does have to be seralized correctly for the exploit to work.
    #if !html5 Polymod.blacklistInstanceFields(openfl.filesystem.FileStream, ['readObject']); #end
    Polymod.blacklistInstanceFields(openfl.net.Socket, ['readObject']);
    Polymod.blacklistInstanceFields(openfl.utils.ByteArray.ByteArrayData, ['readObject']);

    // `funkin.api.*`
    // Contains functions which may allow for cheating and such.
    for (cls in ClassMacro.listClassesInPackage('funkin.api'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      if (polymod.hscript._internal.PolymodScriptClass.importOverrides.exists(className)) continue;
      Polymod.blacklistImport(className);
    }

    // `polymod.*`
    // Contains functions which may allow for un-blacklisting other modules.
    for (cls in ClassMacro.listClassesInPackage('polymod'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // `hscript.*
    // Contains functions which may allow for interpreting unsanitized strings.
    for (cls in ClassMacro.listClassesInPackage('hscript'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // `sys.*`
    // Access to system utilities such as the file system.
    for (cls in ClassMacro.listClassesInPackage('sys'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // `funkin.util.macro.*`
    // CompiledClassList's get function allows access to sys classes
    // None of the classes are suitable for mods anyway
    for (cls in ClassMacro.listClassesInPackage('funkin.util.macro'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // External classes for android that bridge to private JNI methods & callbacks
    Polymod.blacklistImport('funkin.external.android.CallbackUtil');
    Polymod.blacklistImport('funkin.external.android.DataFolderUtil');
    Polymod.blacklistImport('funkin.external.android.JNIUtil');
  }

  /**
   * Build a list of file paths that will be ignored in mods.
   */
  static function buildIgnoreList():Array<String>
  {
    var result = Polymod.getDefaultIgnoreList();

    result.push('.vscode');
    result.push('.idea');
    result.push('.git');
    result.push('.gitignore');
    result.push('.gitattributes');
    result.push('README.md');

    return result;
  }

  static function buildParseRules():polymod.format.ParseRules
  {
    var output:polymod.format.ParseRules = polymod.format.ParseRules.getDefault();
    // Ensure TXT files have merge support.
    output.addType('txt', TextFileFormat.LINES);

    // You can specify the format of a specific file, with file extension.
    // output.addFile("data/introText.txt", TextFileFormat.LINES)
    return output;
  }

  static inline function buildFrameworkParams():polymod.Polymod.FrameworkParams
  {
    return {
      assetLibraryPaths: ['default' => 'preload', 'shared' => 'shared', 'songs' => 'songs', 'videos' => 'videos', 'tutorial' => 'tutorial', 'week1' => 'week1', 'week2' => 'week2', 'week3' => 'week3', 'week4' => 'week4', 'week5' => 'week5', 'week6' => 'week6', 'week7' => 'week7', 'weekend1' => 'weekend1', 'sserafim' => 'sserafim'],
      coreAssetRedirect: CORE_FOLDER,
    }
  }

  /**
   * Retrieve a list of metadata for ALL installed mods, including disabled mods.
   * @return An array of mod metadata
   */
  public static function getAllMods():Array<ModMetadata>
  {
    trace('Scanning the mods folder...');

    if (modFileSystem == null) modFileSystem = buildFileSystem();

    var modMetadata:Array<ModMetadata> = Polymod.scan({
      modRoot: getModFolder(),
      apiVersionRule: API_VERSION_RULE,
      fileSystem: modFileSystem,
      errorCallback: PolymodErrorHandler.onPolymodError
    });
    trace('Found ${modMetadata.length} mods when scanning.');
    return modMetadata;
  }

  /**
   * Retrieve a list of ALL mod IDs, including disabled mods.
   * @return An array of mod IDs
   */
  public static function getAllModIds():Array<String>
  {
    var modIds:Array<String> = [for (i in getAllMods()) i.id];
    return modIds;
  }

  /**
   * Retrieve a list of ALL mod directory names Polymod can load, including disabled mods.
   *
   * Served by `ModRegistry`, which reads the folder itself: Polymod's own listing cannot be used
   * because it silently skips any folder without a metadata file (that is every freshly installed
   * Psych mod).
   *
   * @return An array of mod directory names
   */
  public static function getAllModDirs():Array<String>
  {
    return ModRegistry.loadableDirs();
  }

  /**
   * Retrieve a list of metadata for all enabled mods.
   * @return An array of mod metadata
   */
  public static function getEnabledMods():Array<ModMetadata>
  {
    var modDirs:Array<String> = Save.instance.enabledModDirs.value;
    var modMetadata:Array<ModMetadata> = getAllMods();
    var enabledMods:Array<ModMetadata> = [];
    for (item in modMetadata)
    {
      if (modDirs.indexOf(item.dirName) != -1)
      {
        enabledMods.push(item);
      }
    }
    return enabledMods;
  }

  /**
   * Clear and reload from disk all data assets.
   * Useful for "hot reloading" for fast iteration!
   */
  public static function forceReloadAssets():Void
  {
    // Forcibly clear scripts so that scripts can be edited.
    ModuleHandler.clearModuleCache();
    Polymod.clearScripts();

    // Forcibly reload Polymod so it finds any new files.
    // This will also register all scripts.
    loadEnabledMods();

    // Reload everything that is cached.
    // Currently this freezes the game for a second but I guess that's tolerable?

    // TODO: Reload event callbacks

    // These MUST be imported at the top of the file and not referred to by fully qualified name,
    // to ensure build macros work properly.
    SongEventRegistry.loadEventCache();

    SongRegistry.instance.loadEntries();
    LevelRegistry.instance.loadEntries();
    NoteStyleRegistry.instance.loadEntries();
    PlayerRegistry.instance.loadEntries();
    ConversationRegistry.instance.loadEntries();
    DialogueBoxRegistry.instance.loadEntries();
    SpeakerRegistry.instance.loadEntries();
    AlbumRegistry.instance.loadEntries();
    StageRegistry.instance.loadEntries();
    StickerRegistry.instance.loadEntries();
    FreeplayStyleRegistry.instance.loadEntries();

    CharacterDataParser.loadCharacterCache(); // TODO: Migrate characters to BaseRegistry.
    NoteKindManager.initialize();
    ModuleHandler.loadModuleCache();
    ModuleHandler.callOnCreate();
  }
}
