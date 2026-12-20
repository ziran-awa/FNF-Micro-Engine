package codename.funkin.backend.system;

#if MOD_SUPPORT
import sys.FileSystem;
#end
import flixel.FlxState;
import codename.funkin.backend.assets.AssetsLibraryList;
import codename.funkin.backend.assets.ModsFolder;
import codename.funkin.backend.assets.ModsFolderLibrary;
import codename.funkin.backend.assets.ZipFolderLibrary;
import codename.funkin.backend.chart.EventsData;
import codename.funkin.backend.system.framerate.Framerate;
import codename.funkin.editors.ModConfigWarning;
import codename.funkin.menus.TitleState;
import haxe.io.Path;


@dox(hide)
typedef AddonInfo = {
	var name:String;
	var path:String;
}

/**
 * Simple state used for loading the game
 */
class MainState extends FlxState {
	public static var initiated:Bool = false;

	/**
	 * 加载 CNE 的模组/资源库、Flags、存档、事件与全局脚本。
	 * 返回当前模组是否是压缩包（供 MainState 后续判断是否需要配置警告）。
	 * 集成模式下由 `funkin.system.CneRuntime` 直接调用，不进入 CNE 菜单。
	 */
	public static function initBackendLibraries(isExplicitModReload:Bool):Bool {
		#if sys
		var tempRoot = funkin.system.CneRuntime.getTempRoot();
		CoolUtil.deleteFolder(tempRoot); // delete temp folder
		if (!FileSystem.exists(tempRoot)) FileSystem.createDirectory(tempRoot);
		#end
		Options.save();

		ControlsUtil.resetCustomControls();
		FlxG.bitmap.reset();
		FlxG.sound.destroy(true);

		Paths.assetsTree.reset();

		var isZipMod = false;
		var isCneMod = false;
		var quick_modsPath = ModsFolder.modsPath + ModsFolder.currentModFolder;

		#if MOD_SUPPORT
		inline function isDirectory(path:String):Bool
			return FileSystem.exists(path) && FileSystem.isDirectory(path);

		inline function ltrim(str:String, prefix:String):String
			return str.substr(prefix.length).ltrim();

		inline function loadLib(path:String, name:String)
			Paths.assetsTree.addLibrary(ModsFolder.loadModLib(path, true, name));

		var _lowPriorityAddons:Array<AddonInfo> = [];
		var _highPriorityAddons:Array<AddonInfo> = [];
		var _noPriorityAddons:Array<AddonInfo> = [];

		for (ext in Flags.ALLOWED_ZIP_EXTENSIONS) {
			if (FileSystem.exists(quick_modsPath+"."+ext)) isZipMod = true;
			if (FileSystem.exists(quick_modsPath+"/cnemod."+ext)) isCneMod = true;
			if (isZipMod && isCneMod) break;
		}

		var addonPaths = [
			ModsFolder.addonsPath,
			( (ModsFolder.currentModFolder != null && !isZipMod) ?
				quick_modsPath + "/addons/" : null
			)
		];

		for (path in addonPaths) {
			if (path == null) continue;
			if (!isDirectory(path)) continue;

			for (addon in FileSystem.readDirectory(path)) {
				if (!FileSystem.isDirectory(path + addon)) {
					var extension = Path.extension(addon);
					if (extension != null && Flags.ALLOWED_ZIP_EXTENSIONS.contains(extension.toLowerCase())) addon = Path.withoutExtension(addon);
					else continue;
				}

				var data:AddonInfo = {
					name: addon,
					path: path + addon
				};

				if (addon.startsWith("[LOW]")) _lowPriorityAddons.insert(0, data);
				else if (addon.startsWith("[HIGH]")) _highPriorityAddons.insert(0, data);
				else _noPriorityAddons.insert(0, data);
			}
		}
		#end

		#if GLOBAL_SCRIPT
		codename.funkin.backend.scripting.GlobalScript.destroy();
		#end
		codename.funkin.backend.scripting.Script.staticVariables.clear();

		if (isExplicitModReload)
			MemoryUtil.clearMajor(false);

		#if MOD_SUPPORT
		for (addon in _lowPriorityAddons)
			loadLib(addon.path, ltrim(addon.name, "[LOW]"));

		if (ModsFolder.currentModFolder != null) {
			if (isCneMod)
				loadLib(quick_modsPath + "/cnemod", ModsFolder.currentModFolder);
			else
				loadLib(quick_modsPath, ModsFolder.currentModFolder);
		}

		for (addon in _noPriorityAddons)
			loadLib(addon.path, addon.name);

		for (addon in _highPriorityAddons)
			loadLib(addon.path, ltrim(addon.name, "[HIGH]"));
		#end

		#if TOUCH_CONTROLS
		mobile.funkin.backend.utils.MobileData.init();
		#end

		Flags.reset();
		Flags.load();
		codename.funkin.savedata.FunkinSave.init();

		TranslationUtil.findAllLanguages();
		TranslationUtil.setLanguage(Flags.DISABLE_LANGUAGES ? Flags.DEFAULT_LANGUAGE : null);
		ModsFolder.onModSwitch.dispatch(ModsFolder.currentModFolder); // Loads global.hx
		MusicBeatTransition.script = Flags.DEFAULT_TRANSITION_SCRIPT;
		WindowUtils.resetAffixes(false);
		WindowUtils.setWindow();
		Main.refreshAssets();
		DiscordUtil.init();
		EventsData.reloadEvents();
		ControlsUtil.loadCustomControls();
		TitleState.initialized = false;

		if (Framerate.isLoaded)
			Framerate.instance.reload();

		#if sys
		CoolUtil.safeAddAttributes(funkin.system.CneRuntime.getTempRoot(), NativeAPI.FileAttribute.HIDDEN);
		#end

		for (lib in ModsFolder.getLoadedModsLibs(true)) {
			if (!(lib is ZipFolderLibrary)) continue;
			if (cast(lib, ZipFolderLibrary).PRELOAD_VIDEOS) cast(lib, ZipFolderLibrary).precacheVideos();
		}

		return isZipMod;
	}

	public override function create() {
		super.create();
		final isExplicitModReload:Bool = initiated;
		if (!initiated) {
			Main.loadGameSettings();
		}

		#if mobile
		if (Main.framerateSprite != null) Main.framerateSprite.setScale();
		#end

		initiated = true;

		final isZipMod:Bool = initBackendLibraries(isExplicitModReload);

		var startState:Class<FlxState> = Flags.DISABLE_WARNING_SCREEN ? TitleState : codename.funkin.menus.WarningState;
		var outdatedAPI:Bool = (Flags.MOD_API_VERSION ?? Flags.CURRENT_API_VERSION) < Flags.CURRENT_API_VERSION;

		// In this case if the mod we just loaded a compressed modpack, we can't edit or modify files without decompressing it.
		if (Options.devMode && Options.allowConfigWarning && !isZipMod) {
			var lib:ModsFolderLibrary;
			for (e in Paths.assetsTree.libraries) if ((lib = cast AssetsLibraryList.getCleanLibrary(e)) is ModsFolderLibrary
				&& lib.modName == ModsFolder.currentModFolder)
			{
				if (!outdatedAPI && lib.exists(Paths.ini("config/modpack"), lime.utils.AssetType.TEXT)) break;

				FlxG.switchState(new ModConfigWarning(lib, startState, outdatedAPI));
				return;
			}
		}

		FlxG.switchState(cast Type.createInstance(startState, []));
	}
}
