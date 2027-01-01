package funkin.system;

import flixel.FlxG;
import haxe.io.Path;
import lime.utils.Assets as LimeAssets;
import sys.FileSystem;
import sys.io.File;
import funkin.play.PlayState.PlayStateParams;

/**
 * 在当前 source 前端内启动打包进来的 Codename 运行时后端。
 *
 * 前端/菜单仍由 funkin.* 提供；进入 Codename 歌曲时由这里初始化 CNE 的
 * Assets/Options/Flags/ModsFolder/HScript 后端，并切换到 CNE 原版
 * `codename.funkin.game.PlayState`。
 */
class CneRuntime
{
	public static var initialized:Bool = false;
	public static var root:Null<String> = null;
	public static var assetsRoot:Null<String> = null;
	public static var modsRoot:Null<String> = null;
	public static var addonsRoot:Null<String> = null;

	/** 当前由 source 前端发起的歌曲 id / 难度 / 变体，用于把结算分数写回 source 存档。 */
	public static var currentSourceSongId:Null<String> = null;
	public static var currentSourceDifficulty:Null<String> = null;
	public static var currentSourceVariation:Null<String> = null;

	// 前端的 default 库是 Polymod 的 LimeModLibrary，必须按 lime.utils.AssetLibrary 保存/恢复。
	// 若转成 openfl.utils.AssetLibrary 再做动态转换会得到 null，导致退出后资源全部查不到。
	static var savedDefaultLibrary:Null<lime.utils.AssetLibrary> = null;
	static var cneDefaultLibrary:Null<lime.utils.AssetLibrary> = null;
	static var savedScaleMode:Any = null;
	static var cneScaleMode:Any = null;
	static var savedFixedTimestep:Bool = true;
	static var cneFixedTimestep:Bool = false;
	static var lastModFolder:Null<String> = null;

	public static function getTempRoot():String
	{
		return root == null ? '.temp' : Path.join([root, '.temp']);
	}

	public static function canRun():Bool
	{
		EngineMode.detect();
		if (!EngineMode.isCodeNameRequested()) return false;
		final codeRoot:Null<String> = EngineMode.codeNameRoot;
		final assets:Null<String> = EngineMode.codeNameAssetsRoot;
		return codeRoot != null && assets != null && FileSystem.exists(assets) && FileSystem.isDirectory(assets);
	}

	/** 从当前 source 前端进入指定歌曲的 CNE 原版 PlayState。 */
	public static function enterSong(params:PlayStateParams):Void
	{
		final songObj = params != null ? params.targetSong : null;
		currentSourceSongId = songObj != null ? songObj.id : null;
		currentSourceDifficulty = (params != null && params.targetDifficulty != null && params.targetDifficulty.length > 0)
			? params.targetDifficulty
			: funkin.util.Constants.DEFAULT_DIFFICULTY;
		currentSourceVariation = (params != null && params.targetVariation != null && params.targetVariation.length > 0)
			? params.targetVariation
			: funkin.util.Constants.DEFAULT_VARIATION;

		// 同步前端 source 的「歌曲设置」（滚动速度 / 游戏速度 / 方向 / 生命倍率 / 即死 / 练习 / 自动游玩）。
		funkin.play.SourceSongSettings.clear();
		funkin.play.SourceSongSettings.loadFromParams(params, currentSourceSongId, currentSourceVariation);

		final launch = EngineMode.resolveCompanionSong(params);
		enterSongRaw(launch.song, launch.difficulty, launch.variation, launch.modFolder);
	}

	/** 直接按歌曲名进入 CNE PlayState（调试与基础歌曲测试用）。 */
	public static function enterSongDirect(song:String, difficulty:String = 'normal', variation:Null<String> = null, modFolder:Null<String> = null):Void
	{
		if (currentSourceSongId == null || currentSourceSongId.length == 0) currentSourceSongId = song;
		currentSourceDifficulty = difficulty;
		currentSourceVariation = variation != null ? variation : funkin.util.Constants.DEFAULT_VARIATION;
		enterSongRaw(song, difficulty, variation, modFolder);
	}

	/**
	 * 前端 Freeplay 选中歌曲时预取 CNE 原版 `Chart.parse` 要读的谱面 / meta / events 文本：
	 * 后台线程读盘 → 主线程解析（`PlayState.loadSong` → `Chart.parse` 直接命中预读缓存）。
	 * 不初始化 CNE 后端，不改资源库状态；该模组可能还不是当前加载模组，按模组目录额外探测。
	 */
	public static function prefetchSong(params:PlayStateParams):Void
	{
		#if sys
		try
		{
			final songObj = params != null ? params.targetSong : null;
			if (songObj == null) return;
			if (!EngineMode.canRunSongInCurrentMode(songObj.id)) return;

			final launch = EngineMode.resolveCompanionSong(params);
			if (launch.song == null || launch.song.length == 0) return;

			var modsRoot:String = CneRuntime.modsRoot;
			if (modsRoot == null || modsRoot.length == 0)
			{
				final codeRoot:Null<String> = EngineMode.codeNameRoot;
				if (codeRoot != null) modsRoot = Path.join([codeRoot, 'mods-codename']);
			}
			var modRoot:Null<String> = null;
			if (launch.modFolder != null && launch.modFolder.length > 0 && modsRoot != null && modsRoot.length > 0)
				modRoot = Path.join([modsRoot, launch.modFolder]);

			codename.funkin.backend.chart.Chart.prefetch(launch.song, launch.difficulty, launch.variation, modRoot);
		}
		catch (e:Dynamic) {}
		#end
	}

	/** 离开前端 Freeplay 且不进歌时，丢弃已预取的谱面文本（避免一直持有大 JSON）。 */
	public static function clearPrefetch():Void
	{
		#if sys
		try codename.funkin.backend.chart.Chart.clearPreloadedTexts() catch (e:Dynamic) {}
		#end
	}

	static function enterSongRaw(song:String, difficulty:Null<String>, variation:Null<String>, modFolder:Null<String>):Void
	{
		preparePaths();
		prepareModLink(modFolder);

		if (!initialized)
		{
			initBackend();
		}
		else
		{
			// 之后再次进入 CNE 歌曲：切回 CNE 资源库并重建资源树，确保只使用 CodeName/assets。
			activateBackend();
			lastModFolder = modFolder;
			codename.funkin.backend.assets.ModsFolder.currentModFolder = modFolder;
			codename.funkin.backend.system.MainState.initBackendLibraries(false);
		}

		// 每次进歌前把主引擎当前键位同步到 CNE 的 Controls/Options。
		MainKeybindSync.applyToCnE();

		var diff:String = difficulty;
		if (diff == null || diff.length == 0) diff = 'normal';

		trace('[CodeName] Direct PlayState: song=$song diff=$diff variation=$variation');
		codename.funkin.game.PlayState.loadSong(song, diff, variation, false, false);
		// `loadSong` 里的 `Chart.parse` 已经同步消耗完预取文本，清掉剩余候选项。
		codename.funkin.backend.chart.Chart.clearPreloadedTexts();
		FlxG.switchState(new codename.funkin.game.PlayState());
	}

	static function preparePaths():Void
	{
		EngineMode.detect();
		root = EngineMode.codeNameRoot;
		assetsRoot = EngineMode.codeNameAssetsRoot;
		if (root == null || assetsRoot == null) throw 'Codename assets folder was not found.';

		modsRoot = Path.join([root, 'mods-codename']);
		#if android
		// Android 共享存储不能建符号链接：直接复用玩家与前端共用的 mods 目录。
		final sharedMods:Null<String> = funkin.system.MobileSourceAssets.modsRoot();
		if (sharedMods != null && sharedMods.length > 0) modsRoot = sharedMods;
		#end
		addonsRoot = Path.join([root, 'addons']);
		ensureDir(modsRoot);
		ensureDir(addonsRoot);
		ensureDir(getTempRoot());
	}

	static function ensureDir(path:String):Void
	{
		if (!FileSystem.exists(path)) FileSystem.createDirectory(path);
	}

	static function prepareModLink(modFolder:Null<String>):Void
	{
		final autoloadPath:String = Path.join([modsRoot, 'autoload.txt']);
		if (modFolder != null && modFolder.length > 0)
		{
			#if android
			// Android 的 modsRoot 直接就是共享 mods 目录，不需要再建目录联接。
			File.saveContent(autoloadPath, modFolder);
			#else
			final exeDir:String = Path.directory(Sys.programPath());
			final sourceMod:String = Path.join([exeDir, 'mods', modFolder]);
			final linkPath:String = Path.join([modsRoot, modFolder]);
			if (FileSystem.exists(sourceMod) && FileSystem.isDirectory(sourceMod))
			{
				if (!FileSystem.exists(linkPath))
				{
					Sys.command('cmd.exe', ['/c', 'mklink', '/J', linkPath, sourceMod]);
				}
				File.saveContent(autoloadPath, modFolder);
			}
			#end
		}
		else if (FileSystem.exists(autoloadPath))
		{
			FileSystem.deleteFile(autoloadPath);
		}
	}

	static function initBackend():Void
	{
		savedDefaultLibrary = LimeAssets.getLibrary('default');
		savedScaleMode = FlxG.scaleMode;
		savedFixedTimestep = FlxG.fixedTimestep;

		codename.funkin.backend.assets.ModsFolder.modsPath = Path.addTrailingSlash(modsRoot);
		codename.funkin.backend.assets.ModsFolder.addonsPath = Path.addTrailingSlash(addonsRoot);

		// CNE 自定义 Shader 依赖 _camSize 尺寸约定，启用兼容层中的对应开关。
		flixel.FlxCamera.cneShaderSizingEnabled = true;
		// 不创建第二个 FlxGame，只初始化 CNE 的 Main/后端单例。
		new codename.funkin.backend.system.Main(false);
		codename.funkin.backend.system.Main.loadGameSettings();

		// 记下 CNE 的资源库代理与缩放设置，退出时恢复前端，之后再次进入直接切回。
		cneDefaultLibrary = LimeAssets.getLibrary('default');
		cneScaleMode = FlxG.scaleMode;
		cneFixedTimestep = FlxG.fixedTimestep;

		// 与 CNE MainState 相同的模组/后端资源加载流程（不切换到 CNE 菜单）。
		codename.funkin.backend.system.MainState.initBackendLibraries(false);
		// 未启用 Discord RPC 时 config 为 null，模组脚本访问 DiscordUtil.config.clientID 会报错。
		if (codename.funkin.backend.utils.DiscordUtil.config == null)
			codename.funkin.backend.utils.DiscordUtil.config = {};
		// 保留仅通过 HScript 名字引用的运行时类，保证脚本能解析到它们。
		try
		{
			codenamechain.CodeNameScriptRuntime.init();
		}
		catch (e:Dynamic)
		{
			trace('[CodeName] Script runtime registry init failed: $e');
		}
		lastModFolder = codename.funkin.backend.assets.ModsFolder.currentModFolder;
		initialized = true;
	}

	/** 再次进入 CNE 歌曲时恢复 CNE 的资源库与缩放设置。 */
	static function activateBackend():Void
	{
		try
		{
			if (cneDefaultLibrary != null) LimeAssets.registerLibrary('default', cneDefaultLibrary, false);
			if (cneScaleMode != null) FlxG.scaleMode = cast cneScaleMode;
			FlxG.fixedTimestep = cneFixedTimestep;
			flixel.FlxCamera.cneShaderSizingEnabled = true;
		}
		catch (e:Dynamic)
		{
			trace('[CodeName] Failed to activate CNE assets: $e');
		}
	}

	/** 从 CNE PlayState 退出时恢复当前 source 前端的资源库与缩放设置。 */
	public static function restoreFrontend():Void
	{
		funkin.play.SourceSongSettings.clear();
		if (!initialized) return;
		try
		{
			if (savedDefaultLibrary != null)
				LimeAssets.registerLibrary('default', savedDefaultLibrary, false);
			if (savedScaleMode != null) FlxG.scaleMode = cast savedScaleMode;
			FlxG.fixedTimestep = savedFixedTimestep;
			flixel.FlxCamera.cneShaderSizingEnabled = false;
			// CNE 进歌期间可能清理过位图，让 HaxeUI 重新加载风格图片，避免回到设置页时使用失效贴图。
			@:privateAccess if (haxe.ui.Toolkit.assets != null) haxe.ui.Toolkit.assets._imageCache = null;
		}
		catch (e:Dynamic)
		{
			trace('[CodeName] Failed to restore frontend assets: $e');
		}
	}

	/** CNE 歌曲结束 / 角色死亡后退出时，按来源回到 source 前端的 Story 或 Freeplay。 */
	public static function exitToFrontend():Void
	{
		restoreFrontend();
		final storyMode:Bool = funkin.play.PlayStatePlaylist.isStoryMode;
		funkin.ui.transition.LoadingState.transition(function()
		{
			if (storyMode)
			{
				funkin.play.PlayStatePlaylist.reset();
				FlxG.switchState(new funkin.ui.story.StoryMenuState());
			}
			else
			{
				FlxG.switchState(new funkin.ui.freeplay.FreeplayState());
			}
		});
	}

	static var modsReturnState:Null<Void->flixel.FlxState> = null;
	static var embeddedModsMenu:Bool = false;

	static var sourceMenuReturnState:Null<Void->flixel.FlxState> = null;

	/** 不要求当前全局模式已经是 Codename；只要本机存在 CodeName/assets 就能直接进入源码界面。 */
	public static function canOpenSourceMenu():Bool
	{
		EngineMode.detect();
		final codeRoot:Null<String> = EngineMode.codeNameRoot;
		final assets:Null<String> = EngineMode.codeNameAssetsRoot;
		return codeRoot != null && assets != null && FileSystem.exists(assets) && FileSystem.isDirectory(assets);
	}

	/**
	 * 从 source 前端预加载并进入 Codename 源码主菜单（实时交叉淡入过渡）。
	 * 返回时由 CNE MainMenuState 的 BACK 钩子交给 `exitSourceMenu()` 回到传入的来源界面。
	 */
	public static function openSourceMenu(returnState:Void->flixel.FlxState):Bool
	{
		if (!canOpenSourceMenu()) return false;
		sourceMenuReturnState = returnState;
		// 进入 Codename 原生菜单后清掉前端进歌记录，原生选歌由 ScoreSync 按原生曲目信息反查前端 id。
		currentSourceSongId = null;
		currentSourceDifficulty = null;
		currentSourceVariation = null;
		funkin.play.SourceSongSettings.clear();
		final ok:Bool = funkin.system.SourceMenuOverlay.switchToThemed(function()
		{
			preparePaths();
			linkModsForMenu();
			if (!initialized)
			{
				initBackend();
			}
			else
			{
				activateBackend();
				codename.funkin.backend.system.MainState.initBackendLibraries(false);
			}
			MainKeybindSync.applyToCnE();
		}, function()
		{
			return new codename.funkin.menus.MainMenuState();
		}, null, 'cne', false, function()
		{
			sourceMenuReturnState = null;
		});
		if (!ok) sourceMenuReturnState = null;
		return ok;
	}

	/** 从 Codename 源码主菜单返回 source 前端；不在源码界面里时返回 false。 */
	public static function exitSourceMenu():Bool
	{
		if (sourceMenuReturnState == null) return false;
		final factory:Void->flixel.FlxState = sourceMenuReturnState;
		sourceMenuReturnState = null;
		funkin.system.SourceMenuOverlay.switchToThemed(function()
		{
			restoreFrontend();
		}, function()
		{
			return factory != null ? factory() : new funkin.ui.mainmenu.MainMenuState();
		}, null, 'cne', true);
		return true;
	}

	/** Codename 模式下从 source 前端进入 CNE 自己的模组切换界面。 */
	public static function openModsMenu(returnState:Void->flixel.FlxState):Bool
	{
		if (!canRun()) return false;
		modsReturnState = returnState;
		funkin.ui.transition.LoadingState.transition(function()
		{
			preparePaths();
			linkModsForMenu();
			if (!initialized)
			{
				initBackend();
			}
			else
			{
				activateBackend();
				codename.funkin.backend.system.MainState.initBackendLibraries(false);
			}
			MainKeybindSync.applyToCnE();
			embeddedModsMenu = true;
			FlxG.switchState(new CneModsHostState());
		});
		return true;
	}

	static function linkModsForMenu():Void
	{
		#if sys
		#if !android
		if (modsRoot == null) return;
		ensureDir(modsRoot);
		final exeDir:String = Path.directory(Sys.programPath());
		for (dirName in funkin.modding.ModRegistry.dirsOfFormat(funkin.modding.ModFormat.Codename))
		{
			final sourceMod:String = Path.join([exeDir, 'mods', dirName]);
			final linkPath:String = Path.join([modsRoot, dirName]);
			if (!FileSystem.exists(linkPath) && FileSystem.exists(sourceMod) && FileSystem.isDirectory(sourceMod))
				Sys.command('cmd.exe', ['/c', 'mklink', '/J', linkPath, sourceMod]);
		}
		#end
		#end
	}

	/** 模组菜单内切换模组时拦截 CNE 原版的整状态重启，交给宿主返回 source 前端。 */
	public static function onModReloadRequested():Bool
	{
		if (!embeddedModsMenu) return false;
		lastModFolder = codename.funkin.backend.assets.ModsFolder.currentModFolder;
		return true;
	}

	/** 关闭 Codename 模组界面并恢复 source 前端。 */
	public static function finishModsMenu():Void
	{
		if (!embeddedModsMenu) return;
		embeddedModsMenu = false;
		final factory:Void->flixel.FlxState = modsReturnState;
		modsReturnState = null;
		restoreFrontend();
		funkin.ui.transition.LoadingState.transition(function()
		{
			FlxG.switchState(factory != null ? factory() : new funkin.ui.mainmenu.MainMenuState());
		});
	}
}
