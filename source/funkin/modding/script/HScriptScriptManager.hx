package funkin.modding.script;

import funkin.modding.PsychModHandler;
import funkin.modding.psych.PsychLuaScript;
import funkin.modding.psych.PsychMods;
import funkin.modding.script.SongScriptPlan;
import funkin.play.PlayState;

/**
 * Loads and dispatches the `.hx` scripts a mod ships.
 *
 * This is the second script runtime, next to `PsychLuaManager`'s Lua one. It exists because the two
 * engines disagree about the language, not about the *layout*:
 *
 * | | Psych | Codename |
 * |---|---|---|
 * | global | `scripts/*.lua` | `data/global/LIB_<mod>.hx` |
 * | song | `data/<song>/*.lua` | `songs/<song>/scripts/**` |
 * | stage | `stages/<id>.lua` | `data/stages/<id>.hx` |
 * | note type | `custom_notetypes/<kind>.lua` | `data/notes/<kind>.hx` |
 * | event | `custom_events/<kind>.lua` | `data/events/<kind>.hx` |
 * | character | `characters/<id>.lua` | `characters/<id>.hx` |
 *
 * Rather than branch on which engine a mod is, this scans *both* layouts for script files. A Psych
 * mod has no `.hx` files so the Codename probes find nothing, and a Codename mod has no `.lua`
 * files so `PsychLuaManager` finds nothing - the layouts do not collide, and a mod that ships both
 * gets both.
 *
 * Callbacks are dispatched from {@link PsychLuaManager.call}, which is the single entry point every
 * gameplay hook already goes through, so a `.hx` script sees exactly the same callbacks as a Lua
 * one without touching `PlayState`.
 */
@:nullSafety
class HScriptScriptManager
{
  /**
   * Extensions treated as HScript.
   *
   * `hx` / `hscript` / `hsc` / `hxs` are Codename's (`Script.scriptExtensions`). `hxc` is accepted
   * because mods are routinely redistributed as compiled-named-but-source-text files; the content
   * is parsed as source either way, and a real compiled `.hxc` simply fails to parse with a logged
   * error.
   */
  public static final EXTENSIONS:Array<String> = ['hx', 'hscript', 'hsc', 'hxs', 'hxc'];

  /** Every script currently loaded, in load order. */
  static var _scripts:Array<HScriptScript> = [];

  /** Absolute (lowercased) paths already loaded, to stop a file being started twice. */
  static var _seen:Map<String, Bool> = new Map<String, Bool>();

  /** Whether `onCreate` has already run for this set. */
  static var _created:Bool = false;

  /**
   * Load one script by mod-relative path, trying every HScript extension when the caller omits one.
   *
   * @param relative The path inside the mod, without an extension.
   * @return The script, or `null` when no mod ships it or it failed to load.
   */
  public static function load(relative:String):Null<HScriptScript>
  {
    #if sys
    if (relative == null || relative.length == 0) return null;

    var found:Null<String> = resolve(relative);
    if (found == null) return null;

    return loadAbsolute(found, relative);
    #else
    return null;
    #end
  }

  /**
   * 按**绝对路径**加载一个 HScript。
   *
   * `load()` 只能走 Psych 的搜索顺序，而「本曲脚本选择」允许把**别的模组**的文件挂到这首歌上
   * —— 那个模组未必在搜索范围内，所以要有一条按路径直读的入口。
   *
   * @param found 绝对路径。
   * @param label 日志 / 错误里显示的名字；不传就用路径。
   */
  public static function loadAbsolute(found:String, ?label:Null<String>):Null<HScriptScript>
  {
    #if sys
    if (found == null || found.length == 0) return null;

    final display:String = label == null ? found : label;

    var key:String = found.toLowerCase();
    if (_seen.exists(key)) return null;
    _seen.set(key, true);

    // 玩家在本曲脚本选择里关掉了它：文件还在，只是这首歌不要。
    if (SongScriptPlan.isMuted(found))
    {
      log('$display: skipped (关闭于本曲脚本选择)');
      return null;
    }

    var source:Null<String> = null;
    try
    {
      source = sys.io.File.getContent(found);
    }
    catch (e:Dynamic)
    {
      log('$display: could not be read - $e');
      return null;
    }

    if (source == null) return null;

    // 模组里经常顺带放着**真正的 Haxe 源码**（`class VideoSprite extends FlxSpriteGroup {…}`），
    // 它们不是 Codename 脚本，hscript 也解析不了（`public var x:Type;` 会报
    // `Unexpected token: "="`）。按内容判断：出现 `package` / `class` 声明就跳过，
    // 不占用 `_seen`、不打错误日志——那不是"脚本加载失败"，而是文件本来就不是脚本。
    if (looksLikeHaxeModule(source))
    {
      return null;
    }

    var script:HScriptScript = new HScriptScript(found, source, modOf(found));
    if (script.errored) return null;

    // `Function_Stop` has to exist before the first callback runs, not before the load, so seeding
    // it after the top level is fine - nothing reads it until a callback returns it.
    seedSentinels(script);

    _scripts.push(script);
    log('${script.fileName}: loaded (${modOf(found)})');
    return script;
    #else
    return null;
    #end
  }

  /**
   * Load every script inside a mod-relative folder, in name order.
   *
   * Not recursive: Codename scopes song scripts by putting the non-current difficulties in
   * subfolders, and walking into them would start three difficulties' callbacks at once.
   *
   * @param folder The folder, for example `data/global`.
   * @return The scripts which loaded.
   */
  public static function loadFolder(folder:String):Array<HScriptScript>
  {
    var result:Array<HScriptScript> = [];
    if (folder == null || folder.length == 0) return result;

    for (relative in listScripts(folder))
    {
      var script:Null<HScriptScript> = load(relative);
      if (script != null) result.push(script);
    }

    return result;
  }

  /**
   * 判断一份 `.hx` 是**Haxe 模块**（`package` / `class` 声明）而不是 Codename 脚本。
   *
   * Codename 脚本是扁平的顶层 `function onCreate() {}` 声明，没有 `class`。模组目录里混进来的
   * 真 Haxe 源码如果被当脚本解析，会刷 `Unexpected token` 的假错误。
   *
   * @param source 文件内容。
   */
  static function looksLikeHaxeModule(source:String):Bool
  {
    // 只看开头 4KB：模块声明一定在文件头部，避免整篇扫描。
    var head:String = source.length > 4096 ? source.substr(0, 4096) : source;
    return ~/^\s*(package|class|interface|enum|abstract)\s/m.match(head);
  }

  /**
   * Load a MicroMod folder whose name the mod may have overridden in `project.json`.
   *
   * @param field The `project.json` field carrying the folder name (`hxcName`, `shaderName`, ...).
   * @param fallback The default folder name.
   */
  static function loadMicroModFolder(field:String, fallback:String):Array<HScriptScript>
  {
    var result:Array<HScriptScript> = [];

    // `enabledOnly`: 被玩家关掉的 MicroMod 不该继续注入回调。
    for (folder in funkin.modding.micromod.MicroModHandler.folderNames(field, fallback, true))
    {
      if (folder == null || folder.length == 0) continue;
      result = result.concat(loadFolder(folder));
    }

    return result;
  }

  /**
   * Load a script by name from a folder, tolerating case and spelling differences.
   *
   * `data/stages/Foo.hx` and a chart saying `stage: "foo"` are the same stage, and Android's
   * filesystem will not pretend otherwise. The exact path is tried first (the common case); only
   * when that misses is the folder listed and matched on the extension-less file name.
   *
   * @param folder The folder inside the mod.
   * @param name The script name, with or without an extension.
   */
  public static function loadByName(folder:String, name:String):Null<HScriptScript>
  {
    if (folder == null || folder.length == 0 || name == null || name.length == 0) return null;

    var exact:Null<HScriptScript> = load('$folder/$name');
    if (exact != null) return exact;

    var wanted:String = name.toLowerCase();

    for (relative in listScripts(folder))
    {
      var base:String = haxe.io.Path.withoutDirectory(relative);
      var dot:Int = base.lastIndexOf('.');
      if (dot > 0) base = base.substr(0, dot);

      if (base.toLowerCase() != wanted) continue;

      var script:Null<HScriptScript> = load(relative);
      if (script != null) return script;
    }

    return null;
  }

  /**
   * Load the scripts which belong to the song about to be played.
   *
   * Mirrors `PsychLuaManager.loadSongScripts` in ordering: global scripts first, then the stage's,
   * then the characters', then the note types and events the chart names, then the song's own
   * `scripts/` folder.
   *
   * @param songId The song being played.
   * @param stageId The stage it plays on.
   * @param characterIds The characters taking part.
   * @param eventKinds The event kinds the chart uses.
   * @param noteKinds The note kinds the chart uses.
   * @return The scripts which loaded.
   */
  public static function loadSongScripts(songId:Null<String>, stageId:Null<String>, characterIds:Array<String>, eventKinds:Array<String>,
      noteKinds:Array<String>):Array<HScriptScript>
  {
    var result:Array<HScriptScript> = [];

    // Codename's global scripts live one per mod under `data/global/LIB_<mod>`; scanning the whole
    // folder covers that and the plain `data/global/foo.hx` spelling. `scripts/` is Psych's global
    // folder - it only ever holds `.lua` in a Psych mod, but a mod that mixes runtimes expects a
    // `.hx` dropped there to run too, and asking costs one directory read.
    result = result.concat(loadFolder('data/global'));
    result = result.concat(loadFolder('scripts'));

    // MicroMod 的 Haxe 目录（默认 `hxc/`，可用 `project.json` 的 `hxcName` 改名）。
    // 进歌时一起加载：`hxc/` 的顶层代码往往要读 `game`，而启动阶段没有 PlayState。
    result = result.concat(loadMicroModFolder('hxcName', 'hxc'));

    if (stageId != null && stageId.length > 0)
    {
      // 三套布局都要试：
      // - `data/stages/<id>`    —— Codename
      // - `stages/<id>`         —— Psych 的 `startHScriptsNamed('stages/' + curStage + '.hx')`
      // - `scripts/stages/<id>` —— 按类别分目录的写法（DADBATTLEAMtake 就这么放）
      for (folder in ['data/stages', 'stages', 'scripts/stages'])
      {
        var stage:Null<HScriptScript> = loadByName(folder, stageId);
        if (stage != null) result.push(stage);
      }
    }

    for (characterId in characterIds)
    {
      if (characterId == null || characterId.length == 0) continue;

      // Character ids can be `psych:<mod>/<name>`; the script next to the XML is named after the
      // last segment only.
      var name:String = characterId;
      var slash:Int = name.lastIndexOf('/');
      if (slash >= 0) name = name.substr(slash + 1);

      var script:Null<HScriptScript> = loadByName('characters', name);
      if (script != null) result.push(script);
    }

    for (kind in noteKinds)
    {
      if (kind == null) continue;
      var trimmed:String = StringTools.trim(kind);
      if (trimmed.length == 0) continue;

      // `data/notes/`（Codename）与 `custom_notetypes/`（Psych 的
      // `startHScriptsNamed('custom_notetypes/' + notetype + '.hx')`）。
      for (folder in ['data/notes', 'custom_notetypes'])
      {
        var script:Null<HScriptScript> = loadByName(folder, trimmed);
        if (script != null) result.push(script);
      }
    }

    for (kind in eventKinds)
    {
      if (kind == null) continue;
      var trimmed:String = StringTools.trim(kind);
      if (trimmed.length == 0) continue;

      // `data/events/`（Codename）与 `custom_events/`（Psych 的
      // `startHScriptsNamed('custom_events/' + event + '.hx')`）。
      for (folder in ['data/events', 'custom_events'])
      {
        var script:Null<HScriptScript> = loadByName(folder, trimmed);
        if (script != null) result.push(script);
      }
    }

    if (songId != null && songId.length > 0)
    {
      var difficulty:Null<String> = #if sys PlayState.instance?.currentDifficulty #else null #end;

      for (folder in songFolders(songId))
      {
        // Codename's own layout: `songs/<song>/scripts` plus one subfolder per difficulty.
        result = result.concat(loadFolder('songs/$folder/scripts'));

        if (difficulty != null && difficulty.length > 0)
        {
          result = result.concat(loadFolder('songs/$folder/scripts/$difficulty'));
        }

        // Psych's layout, in case a Codename-shaped mod keeps its song scripts under `data/`.
        result = result.concat(loadFolder('data/$folder'));
      }

      // 按类别分目录的写法：`scripts/songs/<歌名>.hx`（DADBATTLEAMtake / qt 都这么放）。
      // 用谱面 id 与 `songFolders` 给出的真实文件夹名各试一次 —— 前者是 id（`dad-beast`），
      // 后者是 `SONG.meta.name` 的拼写，两者不一定相同。
      var songScriptNames:Array<String> = [songId];
      for (folder in songFolders(songId))
      {
        if (!songScriptNames.contains(folder)) songScriptNames.push(folder);
      }

      for (songName in songScriptNames)
      {
        var songScript:Null<HScriptScript> = loadByName('scripts/songs', songName);
        if (songScript != null) result.push(songScript);
      }
    }

    // 玩家手工挂到这首歌上的 HScript（`SongScriptPlan`），可以来自任何模组。
    for (path in SongScriptPlan.extraPaths(SongScriptPlan.KIND_HSCRIPT))
    {
      var script:Null<HScriptScript> = loadAbsolute(path);
      if (script != null) result.push(script);
    }

    return result;
  }

  /**
   * Load the global scripts of every mod, for the states outside gameplay.
   *
   * @return The scripts which loaded.
   */
  public static function loadGlobalScripts():Array<HScriptScript>
  {
    var result:Array<HScriptScript> = [];

    // Psych's `scripts/` folder is Lua-only, but a mod that mixes in `.hx` files expects them to
    // run too, and scanning costs one directory read.
    result = result.concat(loadFolder('scripts'));
    result = result.concat(loadFolder('data/global'));

    // MicroMod 的 Haxe 目录叫 `hxc/`（或 `project.json` 里 `hxcName` 指定的名字）。
    // 不扫这里等于「hxc/ 只被计数、从不执行」—— 指南里那条「hxc 执行 ⬜ 未实现」就是它。
    result = result.concat(loadMicroModFolder('hxcName', 'hxc'));

    return result;
  }

  /**
   * Resolve a mod-relative path to an absolute one, trying every HScript extension.
   *
   * @return The absolute path, or `null`.
   */
  static function resolve(relative:String):Null<String>
  {
    #if sys
    var extension:String = haxe.io.Path.extension(relative).toLowerCase();

    if (EXTENSIONS.indexOf(extension) >= 0)
    {
      return PsychMods.findFile(relative, true);
    }

    for (ext in EXTENSIONS)
    {
      var path:Null<String> = PsychMods.findFile('$relative.$ext', true);
      if (path != null) return path;
    }
    #end

    return null;
  }

  /**
   * Every script file inside a mod-relative folder, as paths suitable for {@link load}.
   *
   * Sorted so the load order does not depend on the filesystem's directory order.
   */
  public static function listScripts(folder:String):Array<String>
  {
    var result:Array<String> = [];
    if (folder == null || folder.length == 0) return result;

    for (ext in EXTENSIONS)
    {
      for (name in PsychMods.listFiles(folder, '.$ext', true))
      {
        var relative:String = '$folder/$name';
        if (!result.contains(relative)) result.push(relative);
      }
    }

    result.sort(function(a:String, b:String):Int return a < b ? -1 : (a > b ? 1 : 0));
    return result;
  }

  /**
   * The song folders which might hold `songs/<folder>/scripts`.
   *
   * Codename names the folder after `SONG.meta.name`, while the id we play is a slug of the same
   * name, so all plausible spellings are tried; `PsychMods.findDirectoryName` then maps a guess
   * onto the real on-disk spelling, which matters on Android where case is significant.
   */
  static function songFolders(songId:String):Array<String>
  {
    var result:Array<String> = [];

    var song:Null<PsychModHandler.PsychSong> = PsychModHandler.psychSongs.get(songId);
    if (song != null && song.name != null)
    {
      for (candidate in [PsychModHandler.formatToSongPath(song.name), PsychModHandler.slugify(song.name)])
      {
        if (candidate != null && candidate.length > 0 && !result.contains(candidate)) result.push(candidate);
      }
    }

    if (!result.contains(songId)) result.push(songId);

    #if sys
    var index:Int = 0;
    while (index < result.length)
    {
      var actual:Null<String> = PsychMods.findDirectoryName('songs/${result[index]}');
      if (actual != null && !result.contains(actual)) result.push(actual);
      index++;
    }
    #end

    return result;
  }

  /**
   * Which mod a resolved path belongs to, for log messages.
   */
  static function modOf(path:String):String
  {
    var root:Null<String> = PsychMods.modsRoot();
    if (root == null || path == null || !path.startsWith(root)) return PsychMods.currentMod();

    var rest:String = path.substr(root.length);
    while (rest.length > 0 && (rest.charAt(0) == '/' || rest.charAt(0) == '\\'))
      rest = rest.substr(1);

    var slash:Int = rest.indexOf('/');
    if (slash < 0) slash = rest.indexOf('\\');
    if (slash <= 0) return PsychMods.currentMod();

    return rest.substring(0, slash);
  }

  /* ===================== dispatch ===================== */

  /** Whether any loaded script implements the named callback. */
  public static function anyHas(callback:String):Bool
  {
    for (script in _scripts)
    {
      if (script != null && script.has(callback)) return true;
    }

    return false;
  }

  /**
   * Invoke a callback on every script which implements it.
   *
   * @return Whether any script was called.
   */
  public static function call(callback:String, args:Array<Dynamic>):Bool
  {
    if (_scripts.length == 0) return false;

    var called:Bool = false;

    for (script in _scripts)
    {
      if (script == null || !script.has(callback)) continue;

      script.call(callback, args);
      called = true;
    }

    return called;
  }

  /**
   * Invoke a callback and report whether any script asked the engine to stop.
   *
   * Same contract as `PsychLuaManager.dispatchStop`: a script returns `Function_Stop` (or the
   * `Lua`/`All` variants) to suppress the built-in handling.
   */
  public static function dispatchStop(callback:String, args:Array<Dynamic>):Bool
  {
    for (script in _scripts)
    {
      if (script == null || !script.has(callback)) continue;

      var result:Dynamic = script.call(callback, args);
      if (PsychLuaScript.isStopSentinel(result)) return true;
    }

    return false;
  }

  /**
   * Make a script see the same `Function_Stop*` sentinels a Lua script does.
   *
   * Comparison happens against the strings `PsychLuaScript` itself compares with, so a `.hx` script
   * returning `Function_Stop` cancels a note exactly like a `.lua` one.
   */
  public static function seedSentinels(script:HScriptScript):Void
  {
    if (script == null || script.interp == null) return;

    var v:Map<String, Dynamic> = script.interp.variables;
    v.set('Function_Stop', PsychLuaScript.FUNCTION_STOP);
    v.set('Function_Continue', PsychLuaScript.FUNCTION_CONTINUE);
    v.set('Function_StopLua', PsychLuaScript.FUNCTION_STOP_LUA);
    v.set('Function_StopHScript', PsychLuaScript.FUNCTION_STOP_HSCRIPT);
    v.set('Function_StopAll', PsychLuaScript.FUNCTION_STOP_ALL);
  }

  /* ===================== lifecycle ===================== */

  /** Every loaded script. */
  public static function all():Array<HScriptScript>
  {
    return _scripts;
  }

  /** How many scripts are loaded. */
  public static function count():Int
  {
    return _scripts.length;
  }

  /** Release every script; called when a song ends or the mod set changes. */
  public static function dispose():Void
  {
    for (script in _scripts)
    {
      if (script == null) continue;
      script.close();
    }

    _scripts = [];
    _seen.clear();
    _created = false;
    _log.resize(0);
  }

  /* ===================== logging ===================== */

  static var _log:Array<String> = [];

  /**
   * Note a message.
   *
   * Kept in memory as well as traced: `PsychLuaManager.printLuaReport` dumps the matching Lua log
   * per song, and having the HScript lines next to it turns "why is my script not running" into one
   * grep instead of adding a trace by hand.
   */
  public static function log(message:String):Void
  {
    if (message == null) return;

    var line:String = '[HScript] $message';
    trace(line);

    // Bounded: a script logging inside `onUpdate` would otherwise grow this forever.
    if (_log.length < 200) _log.push(line);
  }

  /** The log lines collected during the current load. */
  public static function logLines():Array<String>
  {
    return _log;
  }
}
