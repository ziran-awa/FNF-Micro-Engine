
package backend;

import haxe.Json;
import lime.utils.Assets;

import objects.Note;

typedef SwagSong =
{
	var song:String;
	var notes:Array<SwagSection>;
	var events:Array<Dynamic>;
	var bpm:Float;
	var needsVoices:Bool;
	var speed:Float;
	var offset:Float;

	var player1:String;
	var player2:String;
	var gfVersion:String;
	var stage:String;
	var format:String;

	@:optional var gameOverChar:String;
	@:optional var gameOverSound:String;
	@:optional var gameOverLoop:String;
	@:optional var gameOverEnd:String;
	
	@:optional var disableNoteRGB:Bool;

	@:optional var arrowSkin:String;
	@:optional var splashSkin:String;
}

typedef SwagSection =
{
	var sectionNotes:Array<Dynamic>;
	var sectionBeats:Float;
	var mustHitSection:Bool;
	@:optional var altAnim:Bool;
	@:optional var gfSection:Bool;
	@:optional var bpm:Float;
	@:optional var changeBPM:Bool;
}

class Song
{
	public var song:String;
	public var notes:Array<SwagSection>;
	public var events:Array<Dynamic>;
	public var bpm:Float;
	public var needsVoices:Bool = true;
	public var arrowSkin:String;
	public var splashSkin:String;
	public var gameOverChar:String;
	public var gameOverSound:String;
	public var gameOverLoop:String;
	public var gameOverEnd:String;
	public var disableNoteRGB:Bool = false;
	public var speed:Float = 1;
	public var stage:String;
	public var player1:String = 'bf';
	public var player2:String = 'dad';
	public var gfVersion:String = 'gf';
	public var format:String = 'psych_v1';

	public static function convert(songJson:Dynamic) // Convert old charts to psych_v1 format
	{
		if(songJson.gfVersion == null)
		{
			songJson.gfVersion = songJson.player3;
			if(Reflect.hasField(songJson, 'player3')) Reflect.deleteField(songJson, 'player3');
		}

		if(songJson.events == null)
		{
			songJson.events = [];
			for (secNum in 0...songJson.notes.length)
			{
				var sec:SwagSection = songJson.notes[secNum];

				var i:Int = 0;
				var notes:Array<Dynamic> = sec.sectionNotes;
				var len:Int = notes.length;
				while(i < len)
				{
					var note:Array<Dynamic> = notes[i];
					if(note[1] < 0)
					{
						songJson.events.push([note[0], [[note[2], note[3], note[4]]]]);
						notes.remove(note);
						len = notes.length;
					}
					else i++;
				}
			}
		}

		var sectionsData:Array<SwagSection> = songJson.notes;
		if(sectionsData == null) return;

		for (section in sectionsData)
		{
			var beats:Null<Float> = cast section.sectionBeats;
			if (beats == null || Math.isNaN(beats))
			{
				section.sectionBeats = 4;
				if(Reflect.hasField(section, 'lengthInSteps')) Reflect.deleteField(section, 'lengthInSteps');
			}

			for (note in section.sectionNotes)
			{
				var gottaHitNote:Bool = (note[1] < 4) ? section.mustHitSection : !section.mustHitSection;
				note[1] = (note[1] % 4) + (gottaHitNote ? 0 : 4);

				if(!Std.isOfType(note[3], String))
					note[3] = Note.defaultNoteTypes[note[3]]; //compatibility with Week 7 and 0.1-0.3 psych charts
			}
		}
	}

	public static var chartPath:String;
	public static var loadedSongName:String;
	public static function loadFromJson(jsonInput:String, ?folder:String):SwagSong
	{
		if(folder == null) folder = jsonInput;
		PlayState.SONG = getChart(jsonInput, folder);
		loadedSongName = folder;
		chartPath = _lastPath;
		#if windows
		// prevent any saving errors by fixing the path on Windows (being the only OS to ever use backslashes instead of forward slashes for paths)
		chartPath = chartPath.replace('/', '\\');
		#end
		StageData.loadDirectory(PlayState.SONG);
		return PlayState.SONG;
	}

	static var _lastPath:String;

	#if sys
	/**
	 * 选中歌曲时预读谱面 / 事件 JSON 的防抖时长（秒）。
	 * 仿 source-nf / 前端的异步加载：Freeplay 快速连切歌时只读取最后停下来的那首。
	 */
	static inline var PREFETCH_DEBOUNCE:Float = 0.025;

	/**
	 * 预读进内存的谱面 / 事件 json 文本，键为 {@link normalizePath} 规范化后的路径。
	 *
	 * 后台线程只做文件 I/O（`File.getContent`），切回主线程后放入这里；
	 * 主线程 `getChart` 解析时经 {@link readText} 命中，避免切歌 / 进歌时卡在磁盘读取上。
	 * 每条内容读取一次后即丢弃，不长期占用大谱面的原始字符串。
	 */
	static var _preloadedTexts:Null<Map<String, String>> = null;

	static var _prefetchTimer:Null<FlxTimer> = null;
	static var _prefetchRequestId:Int = 0;

	/** 规范化文件路径（统一 `/` 并转小写），让后台读盘与主线程解析的键能对上。 */
	public static function normalizePath(path:String):String
	{
		if (path == null) return '';
		return path.replace('\\', '/').toLowerCase();
	}

	/** 读取文本：命中预读缓存时直接返回内存内容，不再碰磁盘；未命中则照旧同步读文件 / 资源。 */
	public static function readText(path:String):Null<String>
	{
		if (path == null) return null;
		if (_preloadedTexts != null)
		{
			final key:String = normalizePath(path);
			if (_preloadedTexts.exists(key))
			{
				final cached:String = _preloadedTexts.get(key);
				_preloadedTexts.remove(key);
				if (_preloadedTextsEmpty()) _preloadedTexts = null;
				return cached;
			}
		}
		#if MODS_ALLOWED
		if (FileSystem.exists(path))
			return File.getContent(path);
		#end
		return Assets.getText(path);
	}

	static function _preloadedTextsEmpty():Bool
	{
		if (_preloadedTexts == null) return true;
		for (_ in _preloadedTexts.keys()) return false;
		return true;
	}

	/** 清掉预读缓存并作废正在进行 / 排队的预读（离开 Freeplay 时调用，避免持有大谱面文本）。 */
	public static function clearPreloadedTexts():Void
	{
		_prefetchRequestId++;
		if (_prefetchTimer != null)
		{
			_prefetchTimer.cancel();
			_prefetchTimer = null;
		}
		_preloadedTexts = null;
	}

	/**
	 * 请求预读一首歌的谱面与事件 JSON（选中歌曲 / 切难度时调用）。
	 *
	 * 1. 主线程立刻算好路径（依赖 `Mods.currentModDirectory`，调用方需先切好当前模组）；
	 * 2. 25ms 防抖：连切歌只保留最后一次请求；
	 * 3. 后台线程读文件文本 → `MainLoop.runInMainThread` 切回主线程放入缓存；
	 * 4. 真正 `loadFromJson` / `getChart` 时命中缓存；还没读完就退回同步读取（保证正确性）。
	 */
	public static function prefetch(jsonInput:String, ?folder:String):Void
	{
		if (jsonInput == null || jsonInput.length == 0) return;
		if (folder == null) folder = jsonInput;

		final formattedFolder:String = Paths.formatToSongPath(folder);
		final formattedSong:String = Paths.formatToSongPath(jsonInput);
		final chartPath:String = Paths.json('$formattedFolder/$formattedSong');
		final eventsPath:String = Paths.json('$formattedFolder/events');

		final paths:Array<String> = [];
		if (chartPath != null) paths.push(chartPath);
		if (eventsPath != null && eventsPath != chartPath) paths.push(eventsPath);

		_prefetchRequestId++;
		final requestId:Int = _prefetchRequestId;
		if (_prefetchTimer != null)
		{
			_prefetchTimer.cancel();
			_prefetchTimer = null;
		}

		_prefetchTimer = new FlxTimer().start(PREFETCH_DEBOUNCE, function(_)
		{
			_prefetchTimer = null;
			final toRead:Array<String> = [];
			for (path in paths)
				if (FileSystem.exists(path)) toRead.push(path);
			if (toRead.length == 0) return; // 打包资源（Assets.getText）不在这里读，主线程解析时兜底。

			sys.thread.Thread.create(function()
			{
				final files:Map<String, String> = new Map<String, String>();
				for (path in toRead)
				{
					try
					{
						final text:String = File.getContent(path);
						if (text != null) files.set(normalizePath(path), text);
					}
					catch (e:Dynamic) {}
				}

				haxe.MainLoop.runInMainThread(function()
				{
					if (requestId != _prefetchRequestId) return; // 已经切到别的歌 / 离开了 Freeplay
					_preloadedTexts = files;
				});
			});
		});
	}
	#end

	public static function getChart(jsonInput:String, ?folder:String):SwagSong
	{
		if(folder == null) folder = jsonInput;
		var rawData:String = null;
		
		var formattedFolder:String = Paths.formatToSongPath(folder);
		var formattedSong:String = Paths.formatToSongPath(jsonInput);
		_lastPath = Paths.json('$formattedFolder/$formattedSong');

		#if sys
		rawData = readText(_lastPath);
		#else
		#if MODS_ALLOWED
		if(FileSystem.exists(_lastPath))
			rawData = File.getContent(_lastPath);
		else
		#end
			rawData = Assets.getText(_lastPath);
		#end

		return rawData != null ? parseJSON(rawData, jsonInput) : null;
	}

	public static function parseJSON(rawData:String, ?nameForError:String = null, ?convertTo:String = 'psych_v1'):SwagSong
	{
		var songJson:SwagSong = cast Json.parse(rawData);
		if(Reflect.hasField(songJson, 'song'))
		{
			var subSong:SwagSong = Reflect.field(songJson, 'song');
			if(subSong != null && Type.typeof(subSong) == TObject)
				songJson = subSong;
		}

		if(convertTo != null && convertTo.length > 0)
		{
			var fmt:String = songJson.format;
			if(fmt == null) fmt = songJson.format = 'unknown';

			switch(convertTo)
			{
				case 'psych_v1':
					if(!fmt.startsWith('psych_v1')) //Convert to Psych 1.0 format
					{
						trace('converting chart $nameForError with format $fmt to psych_v1 format...');
						songJson.format = 'psych_v1_convert';
						convert(songJson);
					}
			}
		}
		return songJson;
	}
}
