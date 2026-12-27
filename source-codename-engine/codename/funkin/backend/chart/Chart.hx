package codename.funkin.backend.chart;

import codename.funkin.backend.chart.ChartData;
import flixel.util.FlxColor;
import codename.funkin.backend.chart.ChartData;
import haxe.Json;
import haxe.io.Path;

#if sys
import sys.FileSystem;
import sys.io.File;
import sys.thread.Thread;
import flixel.util.FlxTimer;
#end

using StringTools;

enum abstract ChartFormat(Int) {
	var CODENAME = 0;
	var LEGACY = 1;  // also used by many other engines (old Psych, Kade and more)  - Nex
	var VSLICE = 2;
	var PSYCH_NEW = 3;

	@:to public function toString():String {
		return switch(cast (this, ChartFormat)) {
			case CODENAME: "CODENAME";
			case LEGACY: "LEGACY";
			case VSLICE: "VSLICE";
			case PSYCH_NEW: "PSYCH_NEW";
		}
	}

	public static function fromString(str:String, def:ChartFormat = ChartFormat.LEGACY) {
		str = str.toLowerCase();
		str = StringTools.replace(str, " ", "");
		str = StringTools.replace(str, "_", "");
		str = StringTools.replace(str, ".", "");

		if(StringTools.startsWith(str, "psychv1") || StringTools.startsWith(str, "psych1"))
			return PSYCH_NEW;

		return switch(str) {
			case "codename" | "codenameengine": CODENAME;
			case "newpsych" | "psychnew": PSYCH_NEW;
			default: def;
		}
	}
}

class Chart {
	public static final version:String = "1.6.0";

	#if sys
	/**
	 * 选中歌曲时预取谱面 / meta / events 文本的防抖时长（秒）。
	 * 仿 source-nf / 前端的异步加载：Freeplay 快速连切歌时只读最后停下来的那首。
	 */
	static inline final PREFETCH_DEBOUNCE:Float = 0.025;

	/**
	 * 预读进内存的歌曲 json 文本，键为 {@link normalizePath} 规范化后的路径。
	 *
	 * 后台线程只做文件 I/O（`File.getContent`），切回主线程后放入这里；
	 * `parse` / `loadChartMeta` / `loadEventsJson` 解析时经 {@link readText} 命中，
	 * 避免主线程卡在读盘上。每条内容读取一次后即丢弃，不长期占用原始字符串。
	 */
	static var _preloadedTexts:Null<Map<String, String>> = null;

	static var _prefetchTimer:Null<FlxTimer> = null;
	static var _prefetchRequestId:Int = 0;

	/** 规范化文件路径（统一 `/` 并转小写），让后台读盘与主线程解析的键能对上。 */
	public static function normalizePath(path:String):String {
		if (path == null) return '';
		return path.replace('\\', '/').toLowerCase();
	}

	/** 读取歌曲文本：命中预读缓存时直接返回内存内容，不再碰资源库 / 磁盘；否则照旧同步读取。 */
	public static function readText(path:String):Null<String> {
		if (path == null) return null;
		if (_preloadedTexts != null) {
			final key:String = normalizePath(path);
			if (_preloadedTexts.exists(key)) {
				final cached:String = _preloadedTexts.get(key);
				_preloadedTexts.remove(key);
				if (_preloadedTextsEmpty()) _preloadedTexts = null;
				return cached;
			}
		}
		return Assets.getText(path);
	}

	static function _preloadedTextsEmpty():Bool {
		if (_preloadedTexts == null) return true;
		for (_ in _preloadedTexts.keys()) return false;
		return true;
	}

	/** 清掉预读缓存并作废正在排队 / 进行的预读（离开 Freeplay 时调用，避免持有大谱面文本）。 */
	public static function clearPreloadedTexts():Void {
		_prefetchRequestId++;
		if (_prefetchTimer != null) {
			_prefetchTimer.cancel();
			_prefetchTimer = null;
		}
		_preloadedTexts = null;
	}

	/** 构造 `assets/...` 资源路径；assetsTree 尚未建立时退化为纯字符串（Windows 同 `Paths.file`）。 */
	static function contentPath(rel:String):String {
		#if (sys && !windows)
		if (Paths.assetsTree == null) return 'assets/$rel';
		#end
		return Paths.file(rel);
	}

	/** 主线程把 CNE 资源路径解析成真实文件路径（后台线程只做纯 File.getContent，不碰资源库缓存）。 */
	static function resolveRealPath(path:String, ?extraContentRoot:String):Null<String> {
		if (path == null) return null;
		try {
			if (extraContentRoot != null && extraContentRoot.length > 0) {
				var rel:String = path.replace('\\', '/');
				if (rel.startsWith('assets/')) rel = rel.substr(7);
				final root:String = extraContentRoot.endsWith('/') ? extraContentRoot : extraContentRoot + '/';
				final candidate:String = root + rel;
				if (FileSystem.exists(candidate) && !FileSystem.isDirectory(candidate)) return candidate;
			}
			final tree = Paths.assetsTree;
			if (tree != null) {
				var id:String = path.replace('\\', '/');
				if (!id.startsWith('assets/')) id = 'assets/$id';
				for (lib in tree.libraries) {
					final clean = codename.funkin.backend.assets.AssetsLibraryList.getCleanLibrary(lib);
					if (clean is codename.funkin.backend.assets.ModsFolderLibrary) {
						final fsPath:Null<String> = cast(clean, codename.funkin.backend.assets.ModsFolderLibrary).getPath(id);
						if (fsPath != null && FileSystem.exists(fsPath) && !FileSystem.isDirectory(fsPath)) return fsPath;
					}
				}
			}
			if (FileSystem.exists(path) && !FileSystem.isDirectory(path)) return path;
		} catch (e:Dynamic) {}
		return null;
	}

	/**
	 * 请求预取一首歌 `Chart.parse` 会读的文件（谱面 / events / meta 候选）。
	 *
	 * 1. 主线程立刻按 `Paths` 算出候选路径并解析真实文件位置；
	 * 2. 25ms 防抖：连切歌只保留最后一次请求；
	 * 3. 后台线程只读文件文本 → `MainLoop.runInMainThread` 切回主线程放入缓存；
	 * 4. 真正 `Chart.parse` 时命中缓存；还没读完就退回原来的同步读取（保证正确性）。
	 *
	 * @param extraContentRoot 额外探测的模组根目录（前端 Freeplay 预取时该模组可能还不是当前加载模组）。
	 */
	public static function prefetch(songName:String, ?difficulty:String, ?variant:String, ?extraContentRoot:String):Void {
		if (songName == null || songName.length == 0) return;
		if (difficulty == null) difficulty = Flags.DEFAULT_DIFFICULTY;
		#if (sys && !windows)
		if (Paths.assetsTree == null && (extraContentRoot == null || extraContentRoot.length == 0)) return;
		#end

		final variantPart:String = variant != null && variant != '' ? '$variant/' : '';
		final variantSuffix:String = variant != null && variant != '' ? '-$variant' : '';
		final candidates:Array<String> = [
			contentPath('songs/$songName/charts/$variantPart$difficulty.json'),
			contentPath('songs/$songName/events$variantSuffix.json'),
			contentPath('songs/$songName/meta.json'),
			contentPath('songs/$songName/meta-$difficulty.json')
		];
		if (variant != null && variant != '') {
			candidates.push(contentPath('songs/$songName/meta-$variant.json'));
			candidates.push(contentPath('songs/$songName/meta-$variant-$difficulty.json'));
		}

		final reads:Array<Array<String>> = [];
		for (candidate in candidates) {
			if (candidate == null) continue;
			final real:String = resolveRealPath(candidate, extraContentRoot);
			if (real != null) reads.push([normalizePath(candidate), real]);
		}
		if (reads.length == 0) return; // 压缩包 / 资源库里的资源读不到真实文件：主线程解析时同步兜底。

		_prefetchRequestId++;
		final requestId:Int = _prefetchRequestId;
		if (_prefetchTimer != null) {
			_prefetchTimer.cancel();
			_prefetchTimer = null;
		}
		_prefetchTimer = new FlxTimer().start(PREFETCH_DEBOUNCE, function(_) {
			_prefetchTimer = null;
			final toRead = reads;
			Thread.create(function() {
				final files:Map<String, String> = new Map<String, String>();
				for (item in toRead) {
					try {
						final text:String = File.getContent(item[1]);
						if (text != null) files.set(item[0], text);
					} catch (e:Dynamic) {}
				}
				haxe.MainLoop.runInMainThread(function() {
					if (requestId != _prefetchRequestId) return; // 已经切到别的歌 / 离开了 Freeplay
					_preloadedTexts = files;
				});
			});
		});
	}
	#end

	public static function cleanSongData(data:Dynamic):Dynamic {
		if (Reflect.hasField(data, "song")) {
			var field:Dynamic = Reflect.field(data, "song");
			if (field != null && Type.typeof(field) == TObject) // Cant use Reflect.isObject, because it detects strings for some reason
				return field;
		}
		return data;
	}

	public static function detectChartFormat(data:Dynamic):ChartFormat {
		var __temp:Dynamic;  // imma reuse this var so the program doesn't have to get values multiple times  - Nex

		if ((__temp = data.codenameChart) == true || __temp == "true")
			return CODENAME;

		if (Reflect.hasField(data, "version") && Reflect.hasField(data, "scrollSpeed"))
			return VSLICE;

		if ((__temp = cleanSongData(data).format) != null && __temp is String && StringTools.startsWith(__temp, "psych_v1"))
			return PSYCH_NEW;

		return LEGACY;
	}

	public static function loadEventsJson(songName:String, ?variant:String) {
		var variantSuffix = variant != null && variant != "" ? '-$variant' : "";
		var path = Paths.file('songs/${songName}/events$variantSuffix.json');
		var data:Array<ChartEvent> = null;
		if (Assets.exists(path)) {
			try {
				data = Json.parse(readText(path)).events;
				for (event in data) event.global = true;
			} catch(e) Logs.trace('Failed to load song event data for ${songName} ($path): ${Std.string(e)}', ERROR);
		}
		return data;
	}

	inline public static function defaultChartMetaFields(data:ChartMetaData):ChartMetaData {
		data.setFieldDefault("displayName", data.name);

		data.setFieldDefault("bpm", Flags.DEFAULT_BPM);
		data.setFieldDefault("beatsPerMeasure", Flags.DEFAULT_BEATS_PER_MEASURE);
		data.setFieldDefault("stepsPerBeat", Flags.DEFAULT_STEPS_PER_BEAT);
		data.setFieldDefault("icon", Flags.DEFAULT_HEALTH_ICON);
		data.setFieldDefault("coopAllowed", Flags.DEFAULT_COOP_ALLOWED);
		data.setFieldDefault("opponentModeAllowed", Flags.DEFAULT_OPPONENT_MODE_ALLOWED);
		data.setFieldDefault("instSuffix", "");
		data.setFieldDefault("vocalsSuffix", "");
		data.setFieldDefault("needsVoices", true);
		data.setFieldDefault("difficulties", []);
		data.setFieldDefault("variants", []);
		data.setFieldDefault("metas", []);

		return data;
	}

	public static function loadChartMeta(songName:String, ?variant:String, ?difficulty:String, fromMods:Bool = true, includeMetaVariations = true):ChartMetaData {
		var folder = 'songs/$songName', isVariant = false, data:ChartMetaData = null;
		var defaultPaths = [Paths.file('$folder/meta-$difficulty.json'), Paths.file('$folder/meta.json')], variantPaths = [];
		if (difficulty != null) defaultPaths.unshift(Paths.file('$folder/meta-$difficulty.json'));

		if (variant != null && variant != '') {
			variantPaths.push(Paths.file('$folder/meta-$variant.json'));
			if (difficulty != null) variantPaths.unshift(Paths.file('$folder/meta-$variant-$difficulty.json'));
		}

		for (path in variantPaths.concat(defaultPaths)) if (Assets.exists(path)) {
			fromMods = Paths.assetsTree.existsSpecific(path, "TEXT", MODS);
			try {
				var tempData = Json.parse(readText(path));
				tempData.color = CoolUtil.getColorFromDynamic(tempData.color).getDefault(Flags.DEFAULT_COLOR);
				data = tempData;
			} catch(e) Logs.trace('Failed to load song metadata for $songName ($path): ${Std.string(e)}', ERROR);

			if (data != null) {
				isVariant = variantPaths.contains(path);
				break;
			}
		}

		if (data != null) data.name = songName;
		else data = {
			name: songName,
			color: Flags.DEFAULT_COLOR
		};

		if (isVariant) data.variant = variant;
		else data.variant = null;

		defaultChartMetaFields(data);

		if (data.difficulties.length <= 0) {
			var path = 'songs/$songName/charts/';
			if (isVariant) path += '$variant/';

			data.difficulties = [for(f in Paths.getFolderContent(path, false, fromMods ? MODS : SOURCE)) if (Path.extension(f.toUpperCase()) == "JSON") Path.withoutExtension(f)];
			if (data.difficulties.length == 3) {
				var tempDiffs = [];
				for (d in data.difficulties) switch(d.toLowerCase()) {
					case "easy":   tempDiffs.insert(0, d);
					case "normal": tempDiffs.insert(1, d);
					case "hard":   tempDiffs.insert(2, d);
				}
				if (tempDiffs.length == 3) data.difficulties = tempDiffs;
			}
		}

		data.metas = [];
		if (includeMetaVariations && data.variants.length > 0) for (variant in data.variants) {
			if (!data.metas.exists(variant) && Assets.exists(Paths.file('songs/$songName/meta-$variant.json'))) {
				var meta = loadChartMeta(songName, variant, fromMods);
				if (meta.variant != null) data.metas.set(variant, meta);
			}
		}

		return data;
	}

	public static function parse(songName:String, ?difficulty:String, ?variant:String):ChartData {
		if (difficulty == null) difficulty = Flags.DEFAULT_DIFFICULTY;

		var chartPath = Paths.chart(songName, difficulty, variant);
		var base:ChartData = {
			strumLines: [],
			noteTypes: [],
			events: [],
			meta: {
				name: null
			},
			scrollSpeed: Flags.DEFAULT_SCROLL_SPEED,
			stage: Flags.DEFAULT_STAGE,
			codenameChart: true,
			fromMods: Paths.assetsTree.existsSpecific(chartPath, "TEXT", MODS)
		};

		var valid:Bool = true, namePrint = '$songName $difficulty' + ((variant != null && variant != '') ? ' ($variant)' : '');
		if (!Assets.exists(chartPath)) {
			Logs.error('Chart for song $namePrint at "$chartPath" was not found.');
			valid = false;
		}
		var data:Dynamic = null;
		if (valid) {
			try data = Json.parse(readText(chartPath))
			catch(e) Logs.trace('Could not parse chart for song $namePrint: ${Std.string(e)}', ERROR, RED);
		}

		/**
		 * CHART CONVERSION
		 */
		#if REGION
		if (data != null) switch (detectChartFormat(data)) {
			case CODENAME:
				// backward compat on events since it caused problems
				var eventTypesToString:Map<Int, String> = [
					-1 => "HScript Call",
					0 => "Unknown",
					1 => "Camera Movement",
					2 => "BPM Change",
					3 => "Alt Animation Toggle",
				];

				if (data.events == null) data.events = [];
				for (event in cast(data.events, Array<Dynamic>)) if (Reflect.hasField(event, "type")) {
					if (event.type != null)
						event.name = eventTypesToString[event.type];
					Reflect.deleteField(event, "type");
				}

				base = data;
			case PSYCH_NEW: PsychParser.parse(data, base);
			case VSLICE: Logs.trace("Couldn't parse V-Slice chart because it's not supported on runtime, it MUST be imported and converted in the new song editor window.", ERROR, RED);
			case LEGACY: FNFLegacyParser.parse(data, base);
		}
		#end

		var loadedMeta = loadChartMeta(songName, variant, difficulty, base.fromMods, false);
		if (base.meta == null) base.meta = loadedMeta;
		else {
			for (field in Reflect.fields(base.meta)) {
				var f = Reflect.field(base.meta, field);
				if (f != null) Reflect.setField(loadedMeta, field, f);
			}
			base.meta = loadedMeta;
		}

		/**
		 * events.json LOADING
		 */
		#if REGION
		var extraEvents:Array<ChartEvent> = loadEventsJson(songName, variant);
		if (extraEvents != null) base.events = base.events.concat(extraEvents);
		#end

		/**
		 * Set defaults on strum lines
		*/
		for(strumLine in base.strumLines) {
			if(strumLine.keyCount == null)
				strumLine.keyCount = 4;
		}

		return base;
	}

	public static function addNoteType(chart:ChartData, noteTypeName:String):Int {
		switch(noteTypeName.trim()) {
			case "Default Note" | null | "":
				return 0;
			default:
				var index = chart.noteTypes.indexOf(noteTypeName);
				if (index > -1) return index + 1;
				chart.noteTypes.push(noteTypeName);
				return chart.noteTypes.length;
		}
	}

	/**
	 * Saves the chart to the specific song folder path.
	 * @param chart Chart to save.
	 * @param difficulty Name of the difficulty (Optional).
	 * @param variant Name of the Variant (Optional).
	 * @param saveSettings (Optional).
	 * @return Filtered chart used for saving.
	 */
	public static function save(chart:ChartData, ?difficulty:String, ?variant:String, ?saveSettings:ChartSaveSettings):ChartData {
		if (difficulty == null) difficulty = Flags.DEFAULT_DIFFICULTY;
		if (saveSettings == null) saveSettings = {};

		var filteredChart = filterChartForSaving(chart, saveSettings.saveMetaInChart, saveSettings.saveLocalEvents, saveSettings.saveGlobalEvents && saveSettings.seperateGlobalEvents != true);

		#if sys
		var songPath = saveSettings.songFolder == null ? 'songs/${chart.meta.name}' : saveSettings.songFolder, variantSuffix = variant != null && variant != "" ? '-$variant' : "", difficultySuffix = difficulty != null && difficulty != "" ? '-$difficulty' : "";
		var metaPath = 'meta$variantSuffix.json', altMetaPath = 'meta${variantSuffix}${difficultySuffix}.json', prettyPrint = saveSettings.prettyPrint == true ? Flags.JSON_PRETTY_PRINT : null, temp:String;
		if ((temp = Paths.assetsTree.getPath('assets/$songPath/$altMetaPath')) != null) { //check for difficulty specific
			songPath = temp.substr(0, temp.length - altMetaPath.length - 1);
			metaPath = temp;
		}
		else if ((temp = Paths.assetsTree.getPath('assets/$songPath/$metaPath')) != null) {
			songPath = temp.substr(0, temp.length - metaPath.length - 1);
			metaPath = temp;
		}
		else if (saveSettings.songFolder == null)
			metaPath = (songPath = '${Paths.getAssetsRoot()}/$songPath') + '/$metaPath';

		var chartFolder = saveSettings.folder == null ? ((variant == null || variant == '') ? 'charts' : 'charts/$variant') : saveSettings.folder;
		var chartPath = '$songPath/$chartFolder/${difficulty.trim()}.json';

		if (saveSettings.saveChart == null || saveSettings.saveChart == true)
			CoolUtil.safeSaveFile(chartPath, Json.stringify(filteredChart, null, prettyPrint));

		if (saveSettings.overrideExistingMeta || !FileSystem.exists(metaPath))
			CoolUtil.safeSaveFile(metaPath, Json.stringify(filterMetaForSaving(chart.meta), null, prettyPrint));

		if (saveSettings.seperateGlobalEvents == true) {
			var eventsPath = '$songPath/events$variantSuffix.json', events = filterEventsForSaving(chart.events, false, true);

			if (events.length != 0) CoolUtil.safeSaveFile(eventsPath, Json.stringify({events: events}, null, prettyPrint));
			else if (FileSystem.exists(eventsPath)) FileSystem.deleteFile(eventsPath); // If there's no events to save, then get rid of the file (if it exists already).
		}
		#end

		return filteredChart;
	}

	public static function filterChartForSaving(chart:ChartData, saveMetaInChart = true, ?saveLocalEvents:Bool, ?saveGlobalEvents:Bool):ChartData {
		var meta = chart.meta, events = chart.events;
		chart.meta = null;
		chart.events = null;

		var data = Reflect.copy(chart); // make a copy of the chart to leave the OG intact

		chart.meta = meta;
		chart.events = events;

		data.meta = saveMetaInChart ? filterMetaForSaving(meta) : null;
		data.events = filterEventsForSaving(events, saveLocalEvents, saveGlobalEvents);
		data.fromMods = null;

		var sortedData:Dynamic = {};
		for (f in Reflect.fields(data)) {
			var v = Reflect.field(data, f);
			if (v != null)
				Reflect.setField(sortedData, f, v);
		}
		return sortedData;
	}

	public static function filterEventsForSaving(events:Array<ChartEvent>, saveLocalEvents = true, saveGlobalEvents = false):Array<ChartEvent> {
		var data = [];
		if (!saveLocalEvents && !saveGlobalEvents) return data;

		for (event in events) if ((saveLocalEvents && event.global != true) || (saveGlobalEvents && event.global == true)) {
			var copy = Reflect.copy(event);
			if (saveLocalEvents ? event.global != true : event.global == true) Reflect.deleteField(copy, "global"); // should NOT delete the field when saving with the local events and the event should have been global  - Nex
			data.push(copy);
		}

		return data;
	}

	public static inline function makeMetaSaveable(meta:ChartMetaData, prettyPrint:Bool = true):String
		return Json.stringify(filterMetaForSaving(meta), null, prettyPrint ? Flags.JSON_PRETTY_PRINT : null);

	public static inline function filterMetaForSaving(meta:ChartMetaData):ChartMetaData {
		var data:Dynamic = Reflect.copy(meta);
		if (data.color != null) data.color = FlxColor.fromInt(data.color).toWebString(); // dont even ask me  - Nex
		Reflect.deleteField(data, "name");
		Reflect.deleteField(data, 'parsedColor');
		Reflect.deleteField(data, 'metas');
		Reflect.deleteField(data, "variant");
		if (data.instSuffix != null && data.instSuffix == "") Reflect.deleteField(data, "instSuffix");
		if (data.vocalsSuffix != null && data.vocalsSuffix == "") Reflect.deleteField(data, "vocalsSuffix");
		if (data.variants != null && data.variants.length == 0) Reflect.deleteField(data, "variants");
		return data;
	}
}

typedef ChartSaveSettings = {
	var ?prettyPrint:Bool;

	var ?saveMetaInChart:Bool;
	var ?saveLocalEvents:Bool;
	var ?saveGlobalEvents:Bool;

	var ?saveChart:Bool;
	var ?overrideExistingMeta:Bool;
	var ?seperateGlobalEvents:Bool;

	var ?folder:String;
	var ?songFolder:String;
}
