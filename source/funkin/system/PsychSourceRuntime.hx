package funkin.system;

import flixel.FlxG;
import sys.FileSystem;
import funkin.play.PlayState.PlayStateParams;

/**
 * 在当前 source 前端内启动打包进来的 Psych Engine 源码后端。
 *
 * 前端/菜单仍由 funkin.* 提供；全局引擎模式选择 Psych 源码时，进入歌曲会交给
 * Psych 原版的 `states.PlayState` 与 `backend.*` 运行。
 */
class PsychSourceRuntime
{
	public static var initialized:Bool = false;

	/** 当前由 source 前端发起的歌曲 id / 难度 / 变体，用于把结算分数写回 source 存档。 */
	public static var currentSongId:Null<String> = null;
	public static var currentDifficulty:Null<String> = null;
	public static var currentVariation:Null<String> = null;

	static var savedFixedTimestep:Bool = true;
	static var savedScaleMode:Any = null;
	static var savedDrawFramerate:Int = 0;
	static var savedUpdateFramerate:Int = 0;
	static var savedPreventDefaultKeys:Array<flixel.input.keyboard.FlxKey> = null;
	static var gameRoot:String = '';
	static var frontendCwd:String = '';
	static var psychRoot:String = '';

	/** 定位游戏根目录与 `<游戏根目录>/Psych`，并为 Psych 的 `mods/` 建立到主 mods 的目录联接。 */
	static function setupPsychRoot():Void
	{
		if (frontendCwd.length > 0) return;
		#if sys
		var root:String = Sys.getCwd();
		if (!FileSystem.exists(haxe.io.Path.join([root, 'assets'])) && !FileSystem.exists(haxe.io.Path.join([root, 'Psych', 'assets'])))
		{
			final exeDir:String = haxe.io.Path.directory(Sys.programPath());
			if (FileSystem.exists(haxe.io.Path.join([exeDir, 'assets'])) || FileSystem.exists(haxe.io.Path.join([exeDir, 'Psych', 'assets'])))
				root = exeDir;
		}
		gameRoot = root;
		frontendCwd = root;

		final candidate:String = haxe.io.Path.join([root, 'Psych']);
		if (FileSystem.exists(haxe.io.Path.join([candidate, 'assets'])) && FileSystem.isDirectory(haxe.io.Path.join([candidate, 'assets'])))
		{
			psychRoot = candidate;
			ensurePsychModsLink(root, candidate);
		}
		else
		{
			// 兼容旧布局：没有 Psych/assets 时退回使用游戏根目录的 assets/shared。
			psychRoot = '';
		}
		#end
	}

	static function ensurePsychModsLink(root:String, targetRoot:String):Void
	{
		#if sys
		final modsTarget:String = haxe.io.Path.join([root, 'mods']);
		final modsLink:String = haxe.io.Path.join([targetRoot, 'mods']);
		if (FileSystem.exists(modsLink) || !FileSystem.exists(modsTarget)) return;
		#if windows
		Sys.command('cmd.exe', ['/c', 'mklink', '/J', modsLink, modsTarget]);
		#else
		Sys.command('ln', ['-s', modsTarget, modsLink]);
		#end
		#end
	}

	static function activatePsychCwd():Void
	{
		#if sys
		if (psychRoot.length > 0) Sys.setCwd(psychRoot);
		#end
	}

	public static function canRun():Bool
	{
		EngineMode.detect();
		return EngineMode.isPsychSourceRequested();
	}

	/** 从当前 source 前端进入指定歌曲的 Psych 原版 PlayState；找不到歌曲时返回 false。 */
	public static function enterSong(params:PlayStateParams):Bool
	{
		if (!initialized) initBackend();
		else activatePsychCwd();
		// 每次进歌前同步主引擎当前键位（可能在设置里中途改过）。
		MainKeybindSync.applyToPsych();

		final songObj = params != null ? params.targetSong : null;
		currentSongId = songObj != null ? songObj.id : null;
		currentDifficulty = (params != null && params.targetDifficulty != null && params.targetDifficulty.length > 0)
			? params.targetDifficulty
			: funkin.util.Constants.DEFAULT_DIFFICULTY;
		currentVariation = (params != null && params.targetVariation != null && params.targetVariation.length > 0)
			? params.targetVariation
			: funkin.util.Constants.DEFAULT_VARIATION;
		// Psych 源码模式只运行 Psych 格式模组的歌曲，拒绝 V-Slice / Codename 等其它格式。
		if (!EngineMode.canRunSongInCurrentMode(songObj != null ? songObj.id : null))
		{
			trace('[PsychSource] Song "${songObj != null ? songObj.id : null}" is not a Psych mod song, refusing to run.');
			return false;
		}
		var modFolder:Null<String> = null;
		var songName:String = songObj != null ? songObj.songName : '';
		if (songObj != null)
		{
			modFolder = funkin.modding.PsychModHandler.psychSongModFolder(songObj.id);
			final entry = funkin.modding.PsychModHandler.psychSongs.get(songObj.id);
			if (entry != null && entry.name != null && entry.name.length > 0) songName = entry.name;
		}
		var folder:String = resolveChartFolder(songObj != null ? songObj.id : null, songName);
		if (folder.length == 0)
		{
			trace('[PsychSource] Could not resolve song folder for ${params != null ? params.targetSong?.id : null}');
			return false;
		}

		// 先切换模组目录，后面的谱面存在性检查与 Paths.json 才能命中该模组自己的 data 目录。
		backend.Mods.currentModDirectory = modFolder != null ? modFolder : '';

		// 使用模组自己声明的难度列表（例如 Easy,Hard），而不是固定 Easy/Normal/Hard。
		final entry2 = songObj != null ? funkin.modding.PsychModHandler.psychSongs.get(songObj.id) : null;
		final difficulties = collectDifficulties(entry2);
		backend.Difficulty.list = difficulties;

		final requestedDiff:String = (params != null && params.targetDifficulty != null && params.targetDifficulty.length > 0)
			? params.targetDifficulty
			: funkin.util.Constants.DEFAULT_DIFFICULTY;
		final difficultyIndex:Int = resolveDifficultyIndex(requestedDiff, entry2 != null ? entry2.difficulty : null);
		var chosenIndex:Int = difficultyIndex;

		// 1) 直接使用前端索引到的真实谱面文件（文件名可能与难度后缀不一致，例如 yjxzsjs.json）。
		var jsonInput:String = chartInputFromEntry(entry2, requestedDiff);
		if (jsonInput.length == 0 || !chartFileExists(folder, jsonInput))
		{
			jsonInput = '';
			// 2) 从当前难度开始按顺序尝试，最后再尝试无后缀的基础谱面。
			for (offset in 0...difficulties.length)
			{
				final idx:Int = (chosenIndex + offset) % difficulties.length;
				final candidate:String = backend.Highscore.formatSong(folder, idx);
				if (chartFileExists(folder, candidate))
				{
					chosenIndex = idx;
					jsonInput = candidate;
					break;
				}
			}
			if (jsonInput.length == 0 && chartFileExists(folder, folder))
			{
				jsonInput = folder;
				final normalIdx:Int = difficulties.indexOf('normal');
				if (normalIdx >= 0) chosenIndex = normalIdx;
			}
			if (jsonInput.length == 0)
			{
				jsonInput = backend.Highscore.formatSong(folder, chosenIndex);
			}
		}

		states.PlayState.isStoryMode = false;
		states.PlayState.storyDifficulty = chosenIndex;
		states.PlayState.storyPlaylist = [];
		states.PlayState.chartingMode = false;

		trace('[PsychSource] Loading song=$folder diff=$requestedDiff($chosenIndex) mod=$modFolder json=$jsonInput');
		final chart = backend.Song.loadFromJson(jsonInput, folder);
		if (chart == null)
		{
			trace('[PsychSource] Chart not found: $jsonInput');
			return false;
		}

		FlxG.switchState(new states.PlayState());
		return true;
	}

	static function chartInputFromEntry(entry:Null<funkin.modding.PsychModHandler.PsychSong>, requestedDiff:Null<String>):String
	{
		if (entry == null || entry.charts == null) return '';
		final preferred:Array<String> = [];
		if (requestedDiff != null && requestedDiff.length > 0) preferred.push(requestedDiff.toLowerCase());
		if (entry.difficulty != null && entry.difficulty.length > 0) preferred.push(entry.difficulty.toLowerCase());

		for (want in preferred)
		{
			for (chart in entry.charts)
			{
				if (chart == null || chart.path == null || chart.name == null) continue;
				if (chart.name.toLowerCase() != want) continue;
				if (chart.variant != null && chart.variant.length > 0 && chart.variant != funkin.util.Constants.DEFAULT_VARIATION) continue;
				final normalized:String = chart.path.replace('\\', '/');
				final stem:String = haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(normalized));
				if (stem.length > 0) return backend.Paths.formatToSongPath(stem);
			}
		}
		return '';
	}

	static function collectDifficulties(entry:Null<funkin.modding.PsychModHandler.PsychSong>):Array<String>
	{
		final result:Array<String> = [];
		if (entry != null && entry.charts != null)
		{
			for (chart in entry.charts)
			{
				if (chart == null || chart.name == null || chart.name.length == 0) continue;
				if (chart.variant != null && chart.variant.length > 0 && chart.variant != funkin.util.Constants.DEFAULT_VARIATION) continue;
				if (!result.contains(chart.name)) result.push(chart.name);
			}
		}
		if (result.length == 0) return backend.Difficulty.defaultList.copy();
		return result;
	}

	static function resolveChartFolder(songId:Null<String>, songName:String):String
	{
		if (songId != null)
		{
			final entry = funkin.modding.PsychModHandler.psychSongs.get(songId);
			if (entry != null && entry.charts != null)
			{
				for (chart in entry.charts)
				{
					if (chart == null || chart.path == null) continue;
					final normalized:String = chart.path.replace('\\', '/');
					final marker:String = '/data/';
					final idx:Int = normalized.indexOf(marker);
					if (idx >= 0)
					{
						final rest:String = normalized.substr(idx + marker.length);
						final slash:Int = rest.indexOf('/');
						if (slash > 0) return backend.Paths.formatToSongPath(rest.substr(0, slash));
					}
					final songsMarker:String = '/songs/';
					final sIdx:Int = normalized.indexOf(songsMarker);
					if (sIdx >= 0)
					{
						final rest:String = normalized.substr(sIdx + songsMarker.length);
						final slash:Int = rest.indexOf('/');
						if (slash > 0) return backend.Paths.formatToSongPath(rest.substr(0, slash));
					}
				}
			}
		}
		return backend.Paths.formatToSongPath(songName);
	}

	static function chartFileExists(folder:String, jsonInput:String):Bool
	{
		try
		{
			final path:String = backend.Paths.json('${backend.Paths.formatToSongPath(folder)}/${backend.Paths.formatToSongPath(jsonInput)}');
			if (FileSystem.exists(path)) return true;
			return openfl.utils.Assets.exists(path, openfl.utils.AssetType.TEXT);
		}
		catch (e:Dynamic)
		{
			return false;
		}
	}

	static function resolveDifficultyIndex(diffName:Null<String>, primaryDifficulty:Null<String>):Int
	{
		final list:Array<String> = backend.Difficulty.list;
		if (list == null || list.length == 0) return 0;
		if (diffName != null && diffName.length > 0)
		{
			final lowered:String = diffName.toLowerCase();
			for (i in 0...list.length)
			{
				final entry:String = list[i];
				if (entry != null && entry.toLowerCase() == lowered) return i;
			}
		}
		if (primaryDifficulty != null)
		{
			final lowered:String = primaryDifficulty.toLowerCase();
			for (i in 0...list.length)
			{
				if (list[i] != null && list[i].toLowerCase() == lowered) return i;
			}
		}
		// 优先普通难度（无后缀），找不到则用模组的第一份谱面。
		for (i in 0...list.length)
		{
			if (list[i] != null && list[i].toLowerCase() == 'normal') return i;
		}
		return 0;
	}

	static function initBackend():Void
	{
		// Psych 的 Paths 使用相对路径（mods/、assets/），切换到游戏根目录下的 Psych 作为其引擎根目录。
		setupPsychRoot();
		#if sys
		if (frontendCwd.length > 0) Sys.setCwd(frontendCwd);
		#end
		activatePsychCwd();

		savedFixedTimestep = FlxG.fixedTimestep;
		savedScaleMode = FlxG.scaleMode;
		savedDrawFramerate = FlxG.drawFramerate;
		savedUpdateFramerate = FlxG.updateFramerate;
		savedPreventDefaultKeys = FlxG.keys.preventDefaultKeys != null ? FlxG.keys.preventDefaultKeys.copy() : null;

		#if VIDEOS_ALLOWED
		hxvlc.util.Handle.init(#if (hxvlc >= "1.8.0") ['--no-lua'] #end);
		#end

		#if LUA_ALLOWED
		backend.Mods.pushGlobalMods();
		#end
		backend.Mods.loadTopMod();

		backend.Highscore.load();

		#if HSCRIPT_ALLOWED
		setupIris();
		#end
		#if LUA_ALLOWED
		llua.Lua.set_callbacks_function(cpp.Callable.fromStaticFunction(psychlua.CallbackHandler.call));
		#end

		backend.ClientPrefs.loadDefaultKeys();
		backend.ClientPrefs.loadPrefs();
		// 用主引擎的键位覆盖 Psych 自己的默认键位/controls_v3 配置。
		MainKeybindSync.applyToPsych();
		backend.Controls.instance = new backend.Controls();
		backend.Language.reloadPhrases();
		backend.Difficulty.resetList();

		FlxG.fixedTimestep = false;
		FlxG.keys.preventDefaultKeys = [TAB];

		initialized = true;
	}

	#if HSCRIPT_ALLOWED
	static function setupIris():Void
	{
		final Iris = crowplexus.iris.Iris;
		Iris.warn = function(x, ?pos:haxe.PosInfos)
		{
			Iris.logLevel(crowplexus.iris.ErrorSeverity.WARN, x, pos);
		};
		Iris.error = function(x, ?pos:haxe.PosInfos)
		{
			Iris.logLevel(crowplexus.iris.ErrorSeverity.ERROR, x, pos);
		};
		Iris.fatal = function(x, ?pos:haxe.PosInfos)
		{
			Iris.logLevel(crowplexus.iris.ErrorSeverity.FATAL, x, pos);
		};
	}
	#end

	/** 从 Psych PlayState 退出时恢复当前 source 前端的运行设置。 */
	public static function restoreFrontend():Void
	{
		if (!initialized) return;
		try
		{
			#if sys
			if (frontendCwd.length > 0) Sys.setCwd(frontendCwd);
			#end
			FlxG.fixedTimestep = savedFixedTimestep;
			if (savedScaleMode != null) FlxG.scaleMode = cast savedScaleMode;
			if (savedDrawFramerate > 0) FlxG.drawFramerate = savedDrawFramerate;
			if (savedUpdateFramerate > 0) FlxG.updateFramerate = savedUpdateFramerate;
			FlxG.keys.preventDefaultKeys = savedPreventDefaultKeys;
			// Psych 进歌时 Paths.clearStoredMemory 会释放位图，让 HaxeUI 丢弃旧缓存重新加载风格图。
			@:privateAccess if (haxe.ui.Toolkit.assets != null) haxe.ui.Toolkit.assets._imageCache = null;
		}
		catch (e:Dynamic)
		{
			trace('[PsychSource] Failed to restore frontend settings: $e');
		}
	}

	/** Psych 歌曲结束/退出时回到当前 source 前端的 Freeplay。 */
	public static function exitToFrontend():Void
	{
		restoreFrontend();
		funkin.ui.transition.LoadingState.transition(function()
		{
			FlxG.switchState(new funkin.ui.freeplay.FreeplayState());
		});
	}

	static var modsReturnState:Null<Void->flixel.FlxState> = null;

	/** Psych 源码模式下从 source 前端进入 Psych 自己的模组管理界面。 */
	public static function openModsMenu(returnState:Void->flixel.FlxState):Bool
	{
		if (!canRun()) return false;
		modsReturnState = returnState;
		funkin.ui.transition.LoadingState.transition(function()
		{
			if (!initialized) initBackend();
			else activatePsychCwd();
			MainKeybindSync.applyToPsych();
			FlxG.switchState(new states.ModsMenuState());
		});
		return true;
	}

	public static function isModsMenuEmbedded():Bool
	{
		return modsReturnState != null;
	}

	/** 从 Psych ModsMenuState 返回 source 前端。 */
	public static function exitModsMenuToFrontend():Bool
	{
		if (modsReturnState == null) return false;
		final factory:Void->flixel.FlxState = modsReturnState;
		modsReturnState = null;
		restoreFrontend();
		funkin.ui.transition.LoadingState.transition(function()
		{
			FlxG.switchState(factory != null ? factory() : new funkin.ui.mainmenu.MainMenuState());
		});
		return true;
	}

	/** 模组改动需要重启时，先恢复 source 前端环境再按 Psych 原逻辑重置游戏。 */
	public static function prepareRestartFromModsMenu():Void
	{
		if (modsReturnState == null) return;
		modsReturnState = null;
		restoreFrontend();
	}
}
