package funkin.modding.psych;

import haxe.io.Path;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import llua.Lua.Lua_helper;
import funkin.Conductor;
import funkin.Highscore;
import funkin.modding.PolymodHandler;
import funkin.modding.PsychModHandler;
import funkin.modding.script.HScriptScriptManager;
import funkin.modding.script.SongScriptPlan;
import funkin.modding.script.ScriptErrorNotifier;
import funkin.play.PlayState;
import funkin.play.PlayStatePlaylist;
import funkin.play.notes.NoteSprite;
import funkin.play.notes.Strumline;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongNoteData;

/**
 * Finds and loads the Lua scripts shipped by Psych Engine mods.
 *
 * Psych loads scripts from several places during a song, in this order:
 *
 * 1. `scripts/*.lua` in every mod (global scripts)
 * 2. `stages/<stage>.lua`
 * 3. `characters/<character>.lua`
 * 4. `data/<song>/` - every Lua file in the song's folder, plus `data/script.lua`
 * 5. `custom_notetypes/<kind>.lua` and `custom_events/<event>.lua`
 *
 * Only the first four are handled here; the last group is only started when a chart actually
 * uses the note kind or event.
 *
 * @see source-p/states/PlayState.hx for the Psych side.
 */
@:nullSafety
class PsychLuaManager
{
  /**
   * Whether script callbacks (`onCreate`, `onUpdate`, ...) are dispatched.
   *
   * The old "song start freezes the game" report turned out not to be a freeze at all: linc_luajit
   * leaves its native callback trampoline (`event_fn`) null, so the first API call a script made
   * jumped through a null pointer and took the process down below the Haxe runtime - no log, no
   * dialog, just a disappearing window. `PsychLuaScript.initializeNativeCallbackBridge()` now wires
   * that pointer up, and the whole dispatch path has been verified in-game (see
   * `.workbuddy/memory/2026-10-01.md`), so dispatch is on by default.
   *
   * This stays a live-togglable `var` rather than a `final`: the in-game debug console registers
   * `psychCallbacksOn` / `psychCallbacksOff`, which is the quickest way to tell a script problem
   * apart from an engine one without a recompile.
   */
  public static var CALLBACKS_ENABLED:Bool = true;

  /**
   * Whether every callback dispatch is written to the log.
   *
   * Psych runs `onUpdate`/`onUpdatePost`/`onStepHit`/`onBeatHit` on every loaded script every
   * frame; logging each one produces tens of thousands of lines a minute and drowns out the errors
   * worth reading. Turn this on when a script seems not to run at all, off otherwise.
   */
  public static var VERBOSE:Bool = false;

  /**
   * Whether Lua diagnostics are also written to a log file next to the executable.
   *
   * The console output scrolls away and a windowed exe shows no console at all, which made the
   * per-song load report uncollectable for anyone not launching from a terminal. `fileLog()` keeps
   * the same lines in `<exe dir>/psychlua.log`, one session per header, so a failed load or a
   * script runtime error can be read after the fact.
   */
  public static var FILE_LOGGING:Bool = true;

  static var _logHandle:Null<sys.io.FileOutput> = null;

  /** Lines already written to the log file this session, with their repeat counts. */
  static final _seenLines:Map<String, Int> = new Map<String, Int>();

  /**
   * The log file path: next to the executable, i.e. the parent of the `mods/` folder.
   */
  public static function logFilePath():String
  {
    #if sys
    var root:Null<String> = PsychMods.modsRoot();
    if (root != null)
    {
      if (root.endsWith('/mods') || root.endsWith('\\mods')) return root.substr(0, root.length - 5) + '/psychlua.log';
      return root + '/psychlua.log';
    }
    #end
    return 'psychlua.log';
  }

  /**
   * Append one line to `psychlua.log`.
   *
   * Logging must never be able to take the game down: any failure disables it for the session.
   */
  /**
   * True the first time `line` is seen since the last song-load report, false afterwards.
   *
   * Per-frame warnings (hud.lua probing four missing sustain-effect sprites every frame) must not
   * reach stdout or the log file more than once - even plain console writes stall the game then.
   */
  public static function markLoggedLine(line:String):Bool
  {
    if (_seenLines.exists(line)) return false;
    _seenLines.set(line, 1);
    return true;
  }

  public static function fileLog(line:String, force:Bool = false):Void
  {
    #if sys
    if (!FILE_LOGGING) return;
    try
    {
      if (_logHandle == null)
      {
        _logHandle = sys.io.File.append(logFilePath(), false);
        _logHandle.writeString('\n==== session ${Date.now().toString()} ====\n');
      }
      // A per-frame warning (callMethod missing a target, a nil field read...) would otherwise
      // bury everything else - one camGame warning flooded the log with 8k+ lines. hud.lua cycles
      // four different "object not found" warnings per frame, so collapsing *consecutive* repeats
      // misses them; remember every distinct line for the session instead and log a repeat
      // counter every 100 occurrences. `force` bypasses the dedupe for a first logToConsole hit
      // (which has already been recorded by `markLoggedLine`).
      var seen:Int = _seenLines.get(line) ?? 0;
      if (!force && seen > 0)
      {
        seen++;
        _seenLines.set(line, seen);
        if (seen % 100 == 0)
        {
          _logHandle.writeString('$line (repeated x$seen)\n');
          maybeFlush();
        }
        return;
      }
      if (seen == 0) _seenLines.set(line, 1);
      _logHandle.writeString('$line\n');
      maybeFlush();
    }
    catch (e:Dynamic)
    {
      FILE_LOGGING = false;
      _logHandle = null;
    }
    #end
  }

  /**
   * 节流落盘：错误/force 行立即 flush，其余交给 OS 缓冲。
   * 之前每行都 flush——perf 探针每 120 帧产生一条新行，等于每 2 秒一次同步写盘，
   * 在 Windows（尤其开着杀软实时扫描）上就是用户看到的"定期断崖式掉帧"。
   */
  static var _lastFlushTime:Float = 0;

  static function maybeFlush(force:Bool = false):Void
  {
    if (_logHandle == null) return;
    var now:Float = Date.now().getTime();
    // 无论何时，最多每 5 秒兜底 flush 一次，防崩溃时丢太多。
    if (force || now - _lastFlushTime > 5000)
    {
      _logHandle.flush();
      _lastFlushTime = now;
    }
  }

  /**
   * Trace one line and mirror it into the log file.
   */
  public static function emit(line:String):Void
  {
    trace(line);
    fileLog(line);
  }

  /**
   * Milliseconds spent inside `call()` since the last perf probe read. `PlayState` samples this
   * once per reporting window to separate "the Lua callbacks are slow" from "rendering is slow"
   * in stutter reports.
   */
  public static var perfLuaMs:Float = 0;

  /**
   * Every script currently loaded, in load order.
   */
  public static var scripts(get, never):Array<PsychLuaScript>;

  static var _scripts:Array<PsychLuaScript> = [];

  static function get_scripts():Array<PsychLuaScript>
  {
    return _scripts;
  }

  /**
   * The gameplay the loaded scripts are bound to, so scripts loaded later (an event's script, for
   * example) get it too.
   */
  static var _host:Null<PsychLuaHost> = null;

  /**
   * The load report for the current song: which Lua files were found and ran, which were missing,
   * which failed to parse/run, plus runtime errors from the `onCreate` pass.
   *
   * Without this, a `resolveScript` miss returns `null` silently and a script aborting midway only
   * shows one console line - the "which of my 20 scripts actually loaded" question was unanswerable.
   * Printed once per song, right after `onCreate`, and again (runtime section only) on teardown.
   */
  static final _loadReport:Array<LuaReportEntry> = [];

  /**
   * Record one line into the per-song Lua load report.
   */
  static function reportLua(status:String, path:String, detail:String = ''):Void
  {
    _loadReport.push({status: status, path: path, detail: detail});

    // Scripts can be loaded lazily after the per-song report has been dumped (an event's
    // `custom_events/<name>.lua` loads the first time the event fires). A miss at that point would
    // otherwise sit in the report unseen until teardown, so surface it immediately as well.
    if (_loadReportPrinted && (status == 'MISSING' || status == 'FAILED'))
    {
      var suffix:String = detail.length > 0 ? '  -- $detail' : '';
      trace(' ERROR '.error() + '[PsychLua] [${status}] ${path}$suffix');
      fileLog('[PsychLua] [${status}] ${path}$suffix');
    }

    // Only a file that was found and then fell over is worth interrupting the song for. `MISSING`
    // is the normal state of every note kind and event name that has no script (they are probed by
    // name), so it stays in the report and out of the player's face.
    if (status == 'FAILED') ScriptErrorNotifier.reportLoadFailure(path, detail);
  }

  /**
   * Runtime-error bookkeeping, keyed `'<file>|<callback>|<message>'` so a callback that fails every
   * frame is reported to the log file once (and again at 10 / 100 / 1000 repeats) instead of
   * burying it. The per-script total feeds the scene-snapshot census.
   */
  static final _runtimeCounts:Map<String, Int> = new Map<String, Int>();

  static final _runtimeByScript:Map<String, Int> = new Map<String, Int>();

  /**
   * Report a script callback's runtime error to the log file, rate-limited.
   *
   * Before this existed, a Lua error inside a callback was written to stdout only - invisible in
   * the windowed exe - and the script was then disabled for the rest of the song, which read as
   * "the script loaded but nothing it made ever appeared". Psych keeps calling a broken script and
   * merely traces the error, so the engine now does the same: report, keep the script alive.
   *
   * @param fileName The script that owns the callback.
   * @param callback The callback that threw.
   * @param message The error message.
   */
  public static function reportRuntimeError(fileName:String, callback:String, message:String):Void
  {
    var key:String = '$fileName|$callback|$message';

    var held:Null<Int> = _runtimeCounts.get(key);
    var count:Int = held == null ? 0 : held;
    count += 1;
    _runtimeCounts.set(key, count);

    var perScript:Null<Int> = _runtimeByScript.get(fileName);
    _runtimeByScript.set(fileName, (perScript == null ? 0 : perScript) + 1);

    // First hit plus milestones only: a per-frame error would otherwise write megabytes a minute.
    if (count == 1 || count == 10 || count == 100 || count == 1000 || count == 10000)
    {
      var suffix:String = count == 1 ? '' : ' (repeated x$count)';
      fileLog('[PsychLua] [RUNTIME] $fileName.$callback error: $message$suffix');
      reportLua('RUNTIME', fileName, '$callback error: $message$suffix');
    }

    // Surfaced once per distinct error (the notifier de-duplicates on its own key), independent of
    // the log milestones above: the player needs to know the modchart broke, not how many times.
    ScriptErrorNotifier.reportRuntimeError(fileName, callback, message);
  }

  /**
   * Whether the per-song load report has already been dumped (everything after that point loads
   * lazily).
   */
  static var _loadReportPrinted:Bool = false;

  /**
   * Arbitrary objects a script created through `createInstance` (`FlxBackdrop`, custom classes...),
   * keyed by the tag the script gave. Psych keeps these in `MusicBeatState.getVariables()`;
   * cleared per song in `beginForSong`.
   */
  public static final luaVariables:Map<String, Dynamic> = new Map<String, Dynamic>();

  /**
   * Global sprite/text registry shared by every loaded Lua script.
   *
   * Psych puts EVERY object `makeLuaSprite`/`makeLuaText` creates into the one
   * `MusicBeatState.getVariables()` table, so scripts routinely address objects another script
   * built: Show Time!'s `countdown.lua` moves and tweens `boxDARK`/`boxCam`/`score` which
   * `hud.lua` created. Per-script stores returned `nil` for all of those and killed the countdown
   * choreography on `getProperty(...) + offset`. Tags keep an owner so a closing script only
   * removes its own entries.
   */
  static final _globalSprites:Map<String, FlxSprite> = new Map<String, FlxSprite>();

  static final _globalSpriteOwner:Map<String, PsychLuaScript> = new Map<String, PsychLuaScript>();
  static final _globalTexts:Map<String, FlxText> = new Map<String, FlxText>();
  static final _globalTextOwner:Map<String, PsychLuaScript> = new Map<String, PsychLuaScript>();

  public static function registerGlobalSprite(tag:String, sprite:FlxSprite, owner:PsychLuaScript):Void
  {
    _globalSprites.set(tag, sprite);
    _globalSpriteOwner.set(tag, owner);
  }

  public static function unregisterGlobalSprite(tag:String, owner:PsychLuaScript):Void
  {
    if (_globalSpriteOwner.get(tag) == owner)
    {
      _globalSprites.remove(tag);
      _globalSpriteOwner.remove(tag);
    }
  }

  public static function globalGetSprite(tag:String):Null<FlxSprite>
  {
    return _globalSprites.get(tag);
  }

  public static function globalSpriteExists(tag:String):Bool
  {
    return _globalSprites.exists(tag);
  }

  public static function registerGlobalText(tag:String, text:FlxText, owner:PsychLuaScript):Void
  {
    _globalTexts.set(tag, text);
    _globalTextOwner.set(tag, owner);
  }

  public static function unregisterGlobalText(tag:String, owner:PsychLuaScript):Void
  {
    if (_globalTextOwner.get(tag) == owner)
    {
      _globalTexts.remove(tag);
      _globalTextOwner.remove(tag);
    }
  }

  public static function globalGetText(tag:String):Null<FlxText>
  {
    return _globalTexts.get(tag);
  }

  public static function globalTextExists(tag:String):Bool
  {
    return _globalTexts.exists(tag);
  }

  static function clearGlobalObjects():Void
  {
    _globalSprites.clear();
    _globalSpriteOwner.clear();
    _globalTexts.clear();
    _globalTextOwner.clear();
  }

  /**
   * The custom substate a script opened through `openCustomSubstate`, if any.
   *
   * While it is open, sprites created by scripts go into it instead of the stage (Psych's
   * `LuaUtils.getTargetInstance()` does the same), and `PlayState` skips its default pause menu -
   * that is exactly how `hud.lua` builds its custom pause screen.
   */
  public static var customSubstate:Null<PsychCustomSubstate> = null;

  /**
   * Dispatch `onPause` and report whether any script took the pause over.
   *
   * Psych lets a script return `Function_Stop` from `onPause` to replace the default pause menu
   * with its own (usually right before calling `openCustomSubstate`). Without this check the
   * engine's pause menu opens anyway, underneath the script's custom screen.
   */
  public static function onPause():Bool
  {
    if (!CALLBACKS_ENABLED) return false;
    var stopped:Bool = dispatchStop('onPause', []);
    return stopped;
  }

  /**
   * Open a script-driven substate (`openCustomSubstate`).
   *
   * @param name The tag the script's `onCustomSubstateCreate`/`Update`/`Destroy` callbacks receive.
   * @param stopMusic Whether to pause the music (Psych's `openCustomSubstate(name, stopMusic)`).
   */
  public static function openCustomSubstate(name:String, stopMusic:Null<Bool> = false):Void
  {
    if (!CALLBACKS_ENABLED) return;

    closeCustomSubstate();

    var state:Null<PlayState> = _host?.playState();
    if (state == null) return;

    // Psych: `game.persistentUpdate = false; game.persistentDraw = true;` then open the substate.
    state.persistentUpdate = false;
    state.persistentDraw = true;
    if (stopMusic == true) state.shouldSubstatePause = true;

    customSubstate = new PsychCustomSubstate(name);
    customSubstate.parentState = state;
    state.openSubState(customSubstate);
  }

  /**
   * Close the script-driven substate opened by `openCustomSubstate`, if it is open.
   */
  public static function closeCustomSubstate():Void
  {
    var substate:Null<PsychCustomSubstate> = customSubstate;
    customSubstate = null;
    if (substate == null) return;

    // The polite path runs `PlayState.closeSubState`, whose resume logic touches the vocals group
    // and friends. If the state is already half-torn-down that access crashes, and a crash inside
    // `FlxGame.switchState` leaves the next state uncreated - the player sees a black screen.
    // Closing a script substate must never be able to take the game down.
    try
    {
      if (substate.parentState != null && substate.parentState.subState == substate)
      {
        substate.parentState.closeSubState();
      }
    }
    catch (e:Dynamic)
    {
    }
    substate.close();
  }

  /**
   * Dump the per-song Lua load report to the log and the in-game console.
   *
   * @param runtimeOnly When true only the runtime-error section prints (used at song teardown, so
   *   errors from `onUpdate` & co surface without re-listing every file).
   */
  public static function printLuaReport(runtimeOnly:Bool = false):Void
  {
    var loaded:Int = 0;
    var missing:Int = 0;
    var failed:Int = 0;
    var runtime:Int = 0;
    var muted:Int = 0;
    for (entry in _loadReport)
    {
      switch (entry.status)
      {
        case 'LOADED':
          loaded++;
        case 'MISSING':
          missing++;
        case 'FAILED':
          failed++;
        case 'MUTED':
          muted++;
        case 'RUNTIME':
          runtime++;
      }
    }

    if (!runtimeOnly)
    {
      // A fresh song should report its per-frame warnings once again.
      _seenLines.clear();
      emit('[PsychLua] ============ Lua 加载报告 / Lua load report ============');
      for (entry in _loadReport)
      {
        if (entry.status == 'RUNTIME') continue;
        var suffix:String = entry.detail.length > 0 ? '  -- ${entry.detail}' : '';
        emit('[PsychLua] [${entry.status}] ${entry.path}$suffix');
      }
      // 「关闭」单独计数：玩家在本曲脚本选择里关掉的脚本不该算成「未找到」，
      // 否则每次看报告都要重新确认一遍文件到底在不在。
      emit('[PsychLua] 合计: ${loaded} 加载成功, ${muted} 被本曲关闭, ${missing} 未找到, ${failed} 加载失败');
      emit('[PsychLua] 报告文件 / log file: ${logFilePath()}');

      // The `.hx` runtime is reported alongside Lua so "which scripts actually ran" is one block,
      // not two files to cross-reference.
      var hxLines:Array<String> = HScriptScriptManager.logLines();
      emit('[PsychLua] CodeName 式 .hx 脚本: ${HScriptScriptManager.count()} 个已加载');
      for (line in hxLines)
        emit(line);
    }

    if (runtime > 0)
    {
      emit('[PsychLua] ============ Lua 运行错误 / Lua runtime errors ============');
      for (entry in _loadReport)
      {
        if (entry.status != 'RUNTIME') continue;
        emit('[PsychLua] [RUNTIME] ${entry.path}  -- ${entry.detail}');
      }
      emit('[PsychLua] 合计: ${runtime} 个运行时错误');
    }
  }

  /**
   * The event names whose `custom_events/<name>.lua` has been looked up already.
   *
   * Psych keeps the same list (`eventsPushed`) so an event which fires a hundred times only
   * starts its script once.
   */
  static final _eventScripts:Map<String, Bool> = new Map<String, Bool>();

  /**
   * Every note spawned during this song, in the order Psych would have appended it to its `notes`
   * group, paired with which side owns it.
   *
   * Psych keeps one combined `notes` group for both strumlines and addresses a note by its index
   * in that group - the same index is handed to `onSpawnNote`/`goodNoteHit`/`noteMiss` and later
   * used in `getPropertyFromGroup('notes', i, ...)`. V-Slice keeps two per-side arrays, so the
   * combined order and the stable Psych index are reconstructed here. A note keeps its slot for the
   * whole song, which is what makes an index captured in `onSpawnNote` still resolve to the same
   * note at hit time.
   */
  static var _spawnedNotes:Array<PsychNoteEntry> = [];

  /**
   * Every chart note, in Psych spawn order, captured before any of it has spawned.
   *
   * Psych's `unspawnNotes` group holds the notes which have not reached the screen yet; a song
   * script walks it once in `onCreate` to restyle notes (`texture = 'HURTNOTE_assets'`,
   * `noAnimation = true`, a custom `noteType`). V-Slice builds the sprites lazily, so at
   * `onCreate` time there are no sprites to address - the roster keeps the underlying
   * `SongNoteData` plus the overrides a script applies, keyed by the same index Psych uses.
   */
  static var _unspawnNotes:Array<PsychUnspawnNote> = [];

  /**
   * Reverse lookup from a live note to its Psych index.
   */
  static final _noteIndex:Map<NoteSprite, Int> = new Map<NoteSprite, Int>();

  /**
   * Psych's `seenCutscene`: whether the song's intro cutscene has already played.
   *
   * Kept here (not in PlayState) because Psych Lua scripts both read it (in `onStartCountdown`) and
   * write it (from `onEndSong`) to skip a cutscene on the second playthrough. Reset every song in
   * {@link beginForSong} - Psych's `PlayState.seenCutscene` is static but cleared on retry.
   */
  public static var seenCutscene:Bool = false;

  /**
   * `true` only while `onEndSong` scripts are being dispatched, so a `startVideo()` call made from
   * there is treated as an outro video rather than an intro one.
   */
  static var _inEndSongDispatch:Bool = false;

  /**
   * Psych's `endingSong` equivalent. `true` from the moment the `onEndSong` hooks fire until the
   * next song begins, so a `startVideo(..., forMidSong=false)` made *anywhere* - including timer
   * callbacks like Show Time!'s cutscene transition - resumes the right flow when it finishes,
   * exactly like Psych, which decides only on `forMidSong` and `endingSong`.
   */
  public static var songEnding:Bool = false;

  /**
   * `true` only while `onStartCountdown` scripts are being dispatched. A `startVideo()` made here
   * is an intro video (start the countdown when it finishes); anywhere else that is not `onEndSong`
   * is a mid-song overlay (do nothing when it finishes).
   */
  static var _inStartCountdownDispatch:Bool = false;

  /**
   * Values a song script assigns through `setPropertyFromClass('substates.GameOverSubstate', ...)`.
   *
   * Psych exposes the game-over screen as a class with static fields (`characterName`,
   * `deathSoundName`, `loopSoundName`, `endSoundName`); V-Slice builds that screen from the live
   * boyfriend instead, so the values are remembered per song here rather than reflected onto a
   * class. Cleared on retry in `beginForSong`.
   */
  public static final gameOverOverrides:Map<String, Dynamic> = new Map<String, Dynamic>();

  /**
   * Load the global `scripts/*.lua` files of every Psych mod.
   *
   * @return The scripts which loaded successfully.
   */
  public static function loadGlobalScripts():Array<PsychLuaScript>
  {
    var result:Array<PsychLuaScript> = [];

    // Only the folders Psych itself scans for global scripts: `runsGlobally` mods, the shared
    // `mods/` folder and the mod currently being played. Without this restriction every enabled
    // mod's `scripts/*.lua` ran in every song, letting one mod hide/HUD-restyle another mod's
    // song.
    var dirs:Array<String> = PsychMods.globalScriptDirs();

    for (file in listLuaFiles('scripts', dirs))
    {
      var script:Null<PsychLuaScript> = loadScript(file);
      if (script != null) result.push(script);
    }

    // MicroMod 的脚本目录叫 `lua/` 而不是 `scripts/`（可用 `project.json` 的 `luaName` 改名），
    // 且它完全独立于 Psych 的模组列表，所以这里单独按 micromod 自己的根目录扫一遍。
    // 但只加载 `runsGlobally: true` 的模组，或者**当前正在播放的那个模组**：
    // 无差别加载会让某个 micromod 的脚本跑进别的模组的歌里（实测把 `hello.lua` 带进了
    // 无关歌曲的 census）。这与 Psych 的 `runsGlobally` 语义一致。
    final currentMicro:String = PsychMods.currentMod();
    final microDirs:Array<String> = [
      for (dir in funkin.modding.micromod.MicroModHandler.enabledRootDirs())
        if (funkin.modding.micromod.MicroModHandler.runsGloballyFor(Path.withoutDirectory(dir)) || Path.withoutDirectory(dir) == currentMicro) dir
    ];
    for (folder in funkin.modding.micromod.MicroModHandler.folderNames('luaName', 'lua', true))
    {
      if (folder == null || folder.length == 0) continue;
      for (file in listLuaFiles(folder, microDirs))
      {
        var script:Null<PsychLuaScript> = loadScript(file);
        if (script != null) result.push(script);
      }
    }

    return result;
  }

  /**
   * Load the Lua files which belong to one song: its own folder, the shared `data/script.lua`,
   * its stage script, its characters' scripts, and the scripts for the note types and events the
   * chart actually uses.
   *
   * The order mirrors Psych's `PlayState`: the stage and character scripts are started first,
   * then `custom_notetypes/` and `custom_events/`, and the song's own `data/` folder last.
   *
   * @param songId The song id.
   * @param stageId The stage id the song plays on.
   * @param characterIds The characters taking part.
   * @param eventKinds The event kinds used by the chart.
   * @param noteKinds The note kinds used by the chart.
   * @return The scripts which loaded successfully.
   */
  public static function loadSongScripts(songId:Null<String>, stageId:Null<String>, characterIds:Array<String>, eventKinds:Array<String>,
      noteKinds:Array<String>):Array<PsychLuaScript>
  {
    var result:Array<PsychLuaScript> = [];
    // Psych keeps a `filesPushed` list so a script shared by two events, or by both an event and a
    // note type, is only started once. The same file resolving twice would otherwise register its
    // callbacks twice and fire them twice.
    var loadedOnce:Map<String, Bool> = new Map<String, Bool>();

    if (stageId != null && stageId.length > 0)
    {
      // A built-in vanilla stage keeps its behaviour in an HScript `.hxc` (loaded separately by
      // HScriptScriptManager), not a Psych `stages/<id>.lua`. Probing Lua for it is a no-op that
      // only produces a misleading MISSING line - e.g. a Psych chart saying `"stage": "stage"`
      // normalises to `mainStage`, which has no `stages/mainStage.lua`. Stay silent only for
      // built-in stages; a *mod* stage really is expected to ship its own Lua, so keep reporting
      // that as MISSING. If a mod does ship `stages/mainStage.lua`, loadScript still loads it -
      // `silentWhenMissing` only suppresses the diagnostic, not the load.
      var silent:Bool = isBuiltinVanillaStage(stageId);
      var stageScript:Null<PsychLuaScript> = loadScript('stages/$stageId.lua', silent);
      if (stageScript != null) result.push(stageScript);
    }

    for (characterId in characterIds)
    {
      if (characterId == null || characterId.length == 0) continue;
      var scriptCharacterId:String = PsychModHandler.psychCharacterNameFromId(characterId);
      var charScript:Null<PsychLuaScript> = loadScript('characters/$scriptCharacterId.lua');
      if (charScript != null) result.push(charScript);
    }

    // Psych only starts these for the note types and events the chart names, rather than loading
    // every `custom_events/*.lua` in the mod, which is why they are driven by the song's data.
    pushScripts(result, loadedOnce, 'custom_notetypes', noteKinds);
    pushScripts(result, loadedOnce, 'custom_events', eventKinds);

    // `data/script.lua` is shared by every song; a song folder's own files come after it.
    var shared:Null<PsychLuaScript> = loadScript('data/script.lua');
    if (shared != null) result.push(shared);

    if (songId != null && songId.length > 0)
    {
      // Psych uses the song's *folder* name, which is the id with dashes for spaces. Charts are
      // found through the Psych song index instead, so try every folder this song owns. The
      // spellings can collapse onto the same folder (Windows paths are case-insensitive, and
      // `slugify`/`formatToSongPath` differ for punctuation), so dedupe on the lowercased path -
      // loading one file twice would register its callbacks twice.
      var seenDataFiles:Map<String, Bool> = new Map<String, Bool>();

      for (folder in songFolders(songId))
      {
        for (file in listLuaFiles('data/$folder'))
        {
          var dedupeKey:String = file.toLowerCase();
          if (seenDataFiles.exists(dedupeKey)) continue;
          seenDataFiles.set(dedupeKey, true);

          var script:Null<PsychLuaScript> = loadScript(file);
          if (script != null) result.push(script);
        }
      }
    }

    // 玩家手工挂到这首歌上的 Lua（`SongScriptPlan`）。可以来自任何模组 —— 这正是
    // 「混用」的实现点：不走搜索顺序，直接按绝对路径加载。
    for (path in SongScriptPlan.extraPaths(SongScriptPlan.KIND_LUA))
    {
      var duplicate:Bool = false;
      for (script in result)
      {
        if (script != null && script.path.toLowerCase() == path.toLowerCase())
        {
          duplicate = true;
          break;
        }
      }
      if (duplicate) continue;

      var extra:Null<PsychLuaScript> = loadAbsolute(path);
      if (extra != null) result.push(extra);
    }

    return result;
  }

  /**
   * Load one `<folder>/<name>.lua` per name, skipping names already handled.
   *
   * @param result The list to append the loaded scripts to.
   * @param loadedOnce The set of relative paths already loaded, updated in place.
   * @param folder The mod-relative folder holding the scripts.
   * @param names The ids to look up, for example event or note kinds.
   */
  static function pushScripts(result:Array<PsychLuaScript>, loadedOnce:Map<String, Bool>, folder:String, names:Array<String>):Void
  {
    if (names == null) return;

    for (name in names)
    {
      if (name == null) continue;

      var trimmed:String = StringTools.trim(name);
      if (trimmed.length == 0) continue;

      // Built-in event/note types are handled natively (`PsychEventBridge`, the NoteKindManager
      // registrations) - Psych also looks for their Lua first, but it *silently* skips a missing
      // one instead of logging it, so a missing default script is not report-worthy noise.
      if (folder == 'custom_events' && PsychEventBridge.isBuiltin(trimmed)) continue;
      if (folder == 'custom_notetypes' && isBuiltinNoteType(trimmed)) continue;

      var relative:String = '$folder/$trimmed.lua';
      if (loadedOnce.exists(relative)) continue;
      loadedOnce.set(relative, true);

      // Mark preloaded event scripts so `ensureEventScript` does not load a SECOND copy when the
      // event first fires - the copy would have run no `onCreate`, so every object it was meant
      // to create would be missing from its store while its `onEvent` still fires.
      if (folder == 'custom_events') _eventScripts.set(trimmed, true);

      // 舞台自己实现的事件（见 STAGE_HANDLED_EVENTS）在 mod 没带同名脚本时属于正常情况。
      var silent:Bool = folder == 'custom_events' && isStageHandledEvent(trimmed);

      var script:Null<PsychLuaScript> = loadScript(relative, silent);
      if (script != null) result.push(script);
    }
  }

  /**
   * Note kinds Psych implements inside the engine itself. The engine handles their behaviour
   * (noanim via `NoteKindManager`, Hurt Note via `PlayState.goodNoteHit`), so their optional
   * `custom_notetypes/<name>.lua` stubs are looked up silently.
   */
  static final BUILTIN_NOTE_TYPES:Array<String> = [
    'no animation', 'noanim', 'alt animation', 'altanim', 'hurt note', 'hurt', 'gf note', 'gfnote', 'hey!', 'hey'
  ];

  static function isBuiltinNoteType(name:String):Bool
  {
    return BUILTIN_NOTE_TYPES.contains(StringTools.trim(name ?? '').toLowerCase());
  }

  /**
   * Psych events implemented by a *stage* (vanilla `BaseStage` subclass) rather than by a
   * `custom_events/<name>.lua`.
   *
   * 这些事件在 Psych 里由舞台类自己 `eventPushed`/`eventCalled` 处理：`Dadbattle Spotlight` 在
   * `StageWeek1`，`Philly Glow` 在 `Philly`，`Trigger BG Ghouls` 在 `SchoolEvil`……只有该舞台
   * 在场才有行为，别的舞台（比如 mod 自己的 lua 舞台）上它本来就是空操作。Psych 对它们的
   * `custom_events/*.lua` 也只是静默地找一下，找不到就跳过。
   * 我们如果照「未知事件 ⇒ 必须带脚本」去报 MISSING，日志里就会出现
   * `custom_events/Dadbattle Spotlight.lua -- 文件不存在` 这种噪音（bpdyk 的谱面用了这个事件，
   * 舞台却是 `bb`，本来就不该有反应）。
   *
   * 只影响诊断：真有 mod 提供同名脚本时仍然照常加载。
   */
  static final STAGE_HANDLED_EVENTS:Array<String> = [
    'dadbattle spotlight', 'philly glow', 'trigger bg ghouls', 'bg freaks expression', 'kill henchmen'
  ];

  static function isStageHandledEvent(name:String):Bool
  {
    return STAGE_HANDLED_EVENTS.contains(StringTools.trim(name ?? '').toLowerCase());
  }

  /**
   * Replace the loaded script set and refresh the callback routing.
   */
  public static function setLoaded(list:Array<PsychLuaScript>):Void
  {
    _scripts = list;
    refreshCallbacks();
  }

  /**
   * Add scripts to the loaded set and refresh the callback routing.
   */
  public static function add(list:Array<PsychLuaScript>):Void
  {
    for (script in list)
    {
      if (script == null) continue;
      if (_scripts.contains(script)) continue;
      _scripts.push(script);
    }
    refreshCallbacks();
  }

  /**
   * Re-scan every loaded script for the callbacks it defines and re-register them.
   */
  public static function refreshCallbacks():Void
  {
    for (script in _scripts)
    {
      if (script == null || script.closed) continue;
      script.collectCallbacks(KNOWN_CALLBACKS);
    }

    PsychLuaRegistry.setScripts(_scripts);

    var total:Int = 0;
    for (script in _scripts)
    {
      if (script != null && !script.closed) total += script.callbacks.size();
    }
    trace('[PsychLua] ${_scripts.length} script(s) loaded, $total callback(s) registered.');
  }

  /**
   * Publish the song's state to every script, as the plain Lua globals Psych exposes.
   *
   * Psych re-publishes this set every frame (see `source-p/psychlua/FunkinLua.hx`), and mods lean
   * on it constantly: `curStep`, `curBeat`, `mustHitSection`, `health`, `screenWidth` and friends
   * appear in almost every script. A global the engine never sets is `nil` in Lua, and the first
   * comparison or sum against it raises, which aborts the callback that touched it - the script
   * looks like it "partly works" and then silently stops.
   *
   * @param playState The running song, or `null` outside gameplay.
   * @param mustHitSection Whether the chart section under the playhead belongs to the player.
   * @param gfSection Whether the chart section under the playhead belongs to Girlfriend.
   */
  public static function publishGlobals(playState:Null<PlayState>, mustHitSection:Bool, gfSection:Bool):Void
  {
    if (_scripts.length == 0) return;
    if (_globalIndex.count() == 0) initPublishedGlobals();

    var conductor:Conductor = Conductor.instance;
    var step:Int = conductor.currentStep;
    var beat:Int = conductor.currentBeat;
    // `curDecStep` / `curDecBeat` are the same counters with the fraction of the step or beat in
    // progress added, which is what scripts tween against.
    var stepLength:Float = conductor.stepLengthMs;
    var beatLength:Float = conductor.beatLengthMs;
    var decStep:Float = step + (stepLength <= 0 ? 0.0 : (conductor.songPosition % stepLength) / stepLength);
    var decBeat:Float = beat + (beatLength <= 0 ? 0.0 : (conductor.songPosition % beatLength) / beatLength);

    var tallies:Tallies = Highscore.tallies;
    var totalNotes:Int = tallies.totalNotes;
    var totalHit:Int = tallies.totalNotesHit;
    var accuracy:Float = totalNotes <= 0 ? 0.0 : (totalHit * 100.0) / totalNotes;

    // Song timing.
    _g('curStep').value = step;
    _g('curBeat').value = beat;
    _g('curDecStep').value = decStep;
    _g('curDecBeat').value = decBeat;
    _g('curMeasure').value = conductor.currentMeasure;
    _g('curBpm').value = conductor.bpm;
    _g('bpm').value = conductor.bpm;
    // Psych's chart globals (`FunkinLua.hx`): `scrollSpeed` gates a wall of HUD math in
    // Show Time!'s hud.lua (`-112 * scrollSpeed * bpm / 60`) - a nil here killed its onCreate.
    // crochet/stepCrochet are the beat/step lengths in ms.
    _g('scrollSpeed').value = playState?.currentChart?.scrollSpeed ?? 1.0;
    _g('crochet').value = conductor.beatLengthMs;
    _g('stepCrochet').value = conductor.stepLengthMs;
    _g('songLength').value = FlxG.sound.music?.length ?? 0;
    _g('songName').value = playState?.currentChart?.songName ?? '';
    // `mustHitSection` drives the camera boilerplate nearly every Psych stage script carries.
    _g('mustHitSection').value = mustHitSection;
    _g('altAnim').value = false;
    // 谱面把 gf 位留空（`player3: null` / `player3: ""`）时，`gfSection` 仍可能为真（`FocusCamera`
    // 指向 char 2），但 gf 对象压根没建。脚本里 `if gfSection then moveCamera('gf', …)` 这条
    // 分支接着会 `getProperty('gf.x')`，拿到 nil 就在 `midpoint()` 的加法上炸，而且每帧一条
    // —— `trampoline O_O/scripts/camera.lua` 就是这个形状。
    // Psych 那边因为「player3 为空 ⇒ 兜一个默认 gf」才没把这两个条件凑到一起；我们按需求
    // 真的不建她，所以这里得兜住「没有 gf ⇒ 不是 gfSection」。
    _g('gfSection').value = gfSection && playState?.currentStage?.getGirlfriend() != null;
    _g('startedCountdown').value = true;
    _g('inGameOver').value = playState?.isGameOverState == true;
    // `seenCutscene` is deliberately NOT republished here: Psych hands it to each script once
    // at construction as a snapshot, and scripts also write it themselves. Overwriting it per
    // frame would make the `onStartCountdown` intro-video branch unreachable (see
    // PsychLuaScript's constructor).
    _g('isStoryMode').value = PlayStatePlaylist.isStoryMode;
    _g('difficulty').value = difficultyIndex(playState?.currentDifficulty);
    // Psych also publishes the difficulty *name* and the player character id as globals;
    // Show Time!'s hud.lua branches on `difficultyName == 'Normal'/'Hard'`. difficultyDisplayName
    // builds strings, so cache it and only rebuild when the id changes.
    var difficultyId:String = playState?.currentDifficulty ?? '';
    if (difficultyId != _cachedDifficultyId)
    {
      _cachedDifficultyId = difficultyId;
      _cachedDifficultyName = difficultyDisplayName(difficultyId);
    }
    _g('difficultyName').value = _cachedDifficultyName;
    // Psych 同时发布三个角色 id（`FunkinLua` 的 `boyfriendName` / `dadName` / `gfName`）。
    // 只给 `boyfriendName` 时，脚本里 `dadName == 'someChar'` 这类判断恒为假 ——
    // 反正现在是 nil（读都读到），但 nil 比较不会报错、只是永远不成立，更难排查。
    _g('boyfriendName').value = playState?.currentChart?.characters?.player ?? '';
    _g('dadName').value = playState?.currentChart?.characters?.opponent ?? '';
    _g('gfName').value = playState?.currentChart?.characters?.girlfriend ?? '';
    // `curSection` 是小节号（Psych 每 4 拍加一），与 V-Slice 的 `currentMeasure` 同一个东西。
    // 缺了它，`if curSection == 8 then …` 这类分节脚本永远不触发。
    _g('curSection').value = conductor.currentMeasure;
    // Scoring. Psych's `rating` is an accuracy percentage.
    _g('score').value = playState?.songScore ?? 0.0;
    _g('misses').value = tallies.missed;
    _g('hits').value = totalHit;
    _g('combo').value = tallies.combo;
    _g('deaths').value = playState?.deathCounter ?? 0;
    _g('totalPlayed').value = totalNotes;
    _g('totalNotesHit').value = totalHit;
    _g('rating').value = accuracy;
    _g('ratingName').value = '';
    _g('ratingFC').value = '';
    // Player state.
    _g('health').value = playState?.health ?? 1.0;
    _g('healthGainMult').value = 1.0;
    _g('healthLossMult').value = 1.0;
    _g('playbackRate').value = playState?.playbackRate ?? 1.0;
    _g('botPlay').value = playState?.isBotPlayMode == true;
    _g('practice').value = playState?.isPracticeMode == true;
    // Screen size, used by scripts which position HUD elements themselves.
    _g('screenWidth').value = FlxG.width;
    _g('screenHeight').value = FlxG.height;
    // Psych exposes the downscroll preference as a bare global; many HUD scripts branch on it.
    _g('downscroll').value = funkin.Preferences.downscroll;

    // Psych 把几个**设置开关**也当全局发出去，脚本会在 onCreate 里按它们决定要不要自己画 HUD、
    // 要不要做震屏闪光。只发 `downscroll` 时这些判断读到 nil（恒假），mod 的整套分支就静默失效。
    // 每一项都接到本引擎真实存在的设置上，没有对应项的一律不发 —— 编个假值比缺更糟。
    _g('curStage').value = playState?.currentStageId ?? '';
    _g('framerate').value = funkin.Preferences.framerate;
    _g('flashingLights').value = funkin.Preferences.flashingLights;
    _g('ghostTapping').value = funkin.Preferences.ghostTapping;
    _g('cameraZoomOnBeat').value = funkin.Preferences.zoomCamera;
    // Psych 的 `lowQuality` 是「关掉花哨效果」；V-Slice 用三档 `graphicsQuality`，低档即对应。
    _g('lowQuality').value = funkin.Preferences.graphicsQuality == 'low';

    // Psych 把每个 receptor 的**静止位置**发布成 `defaultPlayerStrumX0..3` /
    // `defaultOpponentStrumX0..3`（以及 Y 版本），而且只在 `startCountdown()` 里
    // `generateStaticArrows()` 之后**发一次**（source-p/states/PlayState.hx:973）。
    //
    // 这里必须照做、不能每帧刷新：`script.lua` 每帧
    // `setPropertyFromGroup('strumLineNotes.members', i, 'x', defaultPlayerStrumX0)`
    // 想把 receptor 拉回原位，如果 default 每帧等于「当前 x」，两边互相追随，
    // 复位就成了 no-op，脚本对音符的任何移动都会被锁死在原地。
    //
    // 等 strum 真的生成出来再发（第一帧它们还不存在），之后保持不动。
    if (!_strumDefaultsPublished)
    {
      var playerLine:Null<Strumline> = playState?.playerStrumline;
      var opponentLine:Null<Strumline> = playState?.opponentStrumline;
      var ready:Bool = false;

      if (playerLine != null)
      {
        for (i in 0...4)
        {
          var playerReceptor = playerLine.getByIndex(i);
          if (playerReceptor == null) continue;
          _strumEntries[0][0][i].value = playerReceptor.x;
          _strumEntries[0][1][i].value = playerReceptor.y;
          ready = true;
        }
      }
      if (opponentLine != null)
      {
        for (i in 0...4)
        {
          var opponentReceptor = opponentLine.getByIndex(i);
          if (opponentReceptor == null) continue;
          _strumEntries[1][0][i].value = opponentReceptor.x;
          _strumEntries[1][1][i].value = opponentReceptor.y;
          ready = true;
        }
      }

      // 至少读到一个 receptor 才算「strum 已经生成」，从这一帧起固定下来。
      if (ready) _strumDefaultsPublished = true;
    }

    // `PlayState.update()` republishes every frame. A diff cache ("only push changed values")
    // was tried here and had to be reverted: freshly loaded scripts came up with every global
    // `nil` (countdown.lua:22, hud.lua:141) despite the cache being cleared on script reload -
    // the full push is what Psych itself does, so match it exactly; the per-frame allocation
    // cost was instead moved out of the loop (persistent table above).
    for (script in _scripts)
    {
      if (script == null || script.closed) continue;

      for (entry in _publishedGlobals)
      {
        script.setGlobal(entry.name, entry.value);
      }

      for (entry in _publishedStrumGlobals)
      {
        script.setGlobal(entry.name, entry.value);
      }
    }
  }

  // ---- publishGlobals 的持久化底表 ----
  // 之前每帧 new 一个 40+ 项的匿名对象数组 + 插值字符串，hxcpp 的 GC 压力表现为周期性
  // 掉帧（"断崖"）。改为：底表只建一次，每帧只原地改 value。名字恒定，值是原生类型。
  static var _publishedGlobals:Array<{name:String, value:Dynamic}> = [];
  static var _publishedStrumGlobals:Array<{name:String, value:Dynamic}> = [];
  // 预生成的 receptor 条目引用，按 [line(0=player,1=opponent)][axis(0=X,1=Y)][0..3] 取，
  // 避免每帧插值 "defaultPlayerStrumX$i" 这类字符串。
  static var _strumEntries:Array<Array<Array<{name:String, value:Dynamic}>>> = [];
  /// `defaultPlayerStrumX0..3` 等「静止位置」是否已经发布过。Psych 只在
  /// `startCountdown()` 发一次；换歌时置回 `false`，让新一局的 receptor 位置重新采样。
  static var _strumDefaultsPublished:Bool = false;
  static var _globalIndex:Map<String, {name:String, value:Dynamic}> = new Map<String, {name:String, value:Dynamic}>();
  static var _cachedDifficultyId:Null<String> = null;
  static var _cachedDifficultyName:Null<String> = null;

  static function _g(name:String):{name:String, value:Dynamic}
  {
    var entry:Null<{name:String, value:Dynamic}> = _globalIndex.get(name);
    if (entry == null)
    {
      entry = {name: name, value: 0};
      _globalIndex.set(name, entry);
      _publishedGlobals.push(entry);
    }
    return entry;
  }

  static function initPublishedGlobals():Void
  {
    _publishedGlobals = [];
    _publishedStrumGlobals = [];
    for (name in [
      'curStep', 'curBeat', 'curDecStep', 'curDecBeat', 'curMeasure', 'curSection', 'curBpm', 'bpm', 'scrollSpeed', 'crochet',
      'stepCrochet', 'songLength', 'songName', 'mustHitSection', 'altAnim', 'gfSection', 'startedCountdown',
      'inGameOver', 'isStoryMode', 'difficulty', 'difficultyName', 'boyfriendName', 'dadName', 'gfName', 'score', 'misses', 'hits',
      'combo', 'deaths', 'totalPlayed', 'totalNotesHit', 'rating', 'ratingName', 'ratingFC', 'health',
      'healthGainMult', 'healthLossMult', 'playbackRate', 'botPlay', 'practice', 'screenWidth', 'screenHeight',
      'downscroll', 'curStage', 'framerate', 'flashingLights', 'ghostTapping', 'cameraZoomOnBeat', 'lowQuality', 'version'
    ])
    {
      var entry:{name:String, value:Dynamic} = {name: name, value: 0};
      _publishedGlobals.push(entry);
      _globalIndex.set(name, entry);
    }
    // Psych publishes its engine version string and mods gate features on it
    // (`scri.lua`: `not version < '0.6.0' and not version > '0.8.0'`). With the global missing the
    // comparison aborted the script's `onSongStart` - and with it the mod's cutscene.
    var versionEntry:Null<{name:String, value:Dynamic}> = _globalIndex.get('version');
    if (versionEntry != null) versionEntry.value = '0.6.3';
    for (line in 0...2)
    {
      var lineName:String = (line == 0) ? 'Player' : 'Opponent';
      var byAxis:Array<Array<{name:String, value:Dynamic}>> = [];
      for (axis in 0...2)
      {
        var axisName:String = (axis == 0) ? 'X' : 'Y';
        var byIndex:Array<{name:String, value:Dynamic}> = [];
        for (i in 0...4)
        {
          // ★ 顺序是 `defaultPlayerStrumX0`（轴在前、序号在后），对齐 Psych 的
          // `set('defaultPlayerStrumX' + i, …)`（source-p/states/PlayState.hx:973）。
          // 写成 `defaultPlayerStrum0X` 时脚本读到的恒为 nil ——
          // `script.lua` 每帧 `setPropertyFromGroup('strumLineNotes.members', i, 'x', defaultPlayerStrumX0)`
          // 会把四个 receptor 全设到 x=nil → 音符叠在一起。
          var name:String = 'default${lineName}Strum$axisName$i';
          var entry:{name:String, value:Dynamic} = {name: name, value: 0.0};
          byIndex.push(entry);
          _publishedStrumGlobals.push(entry);
          _globalIndex.set(name, entry);
        }
        byAxis.push(byIndex);
      }
      _strumEntries.push(byAxis);
    }
  }

  /**
   * Map V-Slice's difficulty id onto the 0-2 index Psych scripts compare against.
   */
  static function difficultyIndex(id:Null<String>):Int
  {
    if (id == null) return 1;

    return switch (id.toLowerCase())
    {
      case 'easy': 0;
      case 'hard': 2;
      case 'erect', 'nightmare': 3;
      default: 1;
    };
  }

  /**
   * Psych's `difficultyName` global is the difficulty's display name (`Normal`, `Hard`, ...),
   * which scripts compare against directly. V-Slice keeps lowercase ids, so title-case them.
   */
  static function difficultyDisplayName(id:Null<String>):String
  {
    if (id == null || id.length == 0) return 'Normal';
    return id.charAt(0).toUpperCase() + id.substr(1).toLowerCase();
  }

  /**
   * Call a callback on every script which implements it.
   *
   * @param callback The callback name.
   * @param args The arguments to pass.
   * @return Whether any script implemented the callback.
   */
  public static function call(callback:String, args:Array<Dynamic>):Bool
  {
    var luaHandled:Bool = PsychLuaRegistry.anyHas(callback);
    // `.hx` scripts run on their own runtime but are dispatched from here, because this function is
    // the single call site every gameplay hook already goes through. Checking the fast path above
    // only for Lua meant a `.hx`-only mod had every callback dropped before it was ever considered.
    var hxHandled:Bool = HScriptScriptManager.anyHas(callback);

    if (!luaHandled && !hxHandled) return false;

    #if sys
    var perfStart:Float = haxe.Timer.stamp();
    #end

    for (script in _scripts)
    {
      if (script == null || script.closed || !script.has(callback)) continue;

      // Off by default: `onUpdate`/`onUpdatePost`/`onStepHit`/`onBeatHit` fire on every script
      // every frame, so logging them all buries the log in tens of thousands of lines per minute
      // and hides the errors that actually matter.
      if (VERBOSE) trace('[PsychLua] -> ${script.fileName}.$callback');

      runScriptCallback(script, callback, args);
    }

    #if sys
    perfLuaMs += (haxe.Timer.stamp() - perfStart) * 1000.0;
    #end

    if (hxHandled) HScriptScriptManager.call(callback, args);

    return true;
  }

  #if sys
  /** 单个脚本回调超过该毫秒数就在日志里记名（定位多秒级卡顿的具体元凶）。 */
  public static inline var SLOW_CALLBACK_MS:Float = 200.0;

  /**
   * 执行单个脚本的回调并计时。耗时超阈值时记录脚本名/回调名，并带上 GC current/usage 前后差：
   * current 大幅回落 = 卡顿是 GC 大回收（脚本只是触发点）；基本持平 = 脚本真的在干活。
   */
  static function runScriptCallback(script:PsychLuaScript, callback:String, args:Array<Dynamic>):Dynamic
  {
    var t0:Float = haxe.Timer.stamp();
    var gcCurBefore:Float = 0;
    var gcUseBefore:Float = 0;
    try
    {
      gcCurBefore = cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_CURRENT) / 1048576.0;
      gcUseBefore = cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_USAGE) / 1048576.0;
    }
    catch (e:Dynamic) {}

    PsychLuaRegistry.enter(script);
    // `llua` resolves an API name through its one global callback table, so point it at this
    // script's closures while it runs. Without this, every script would call the last script's
    // `makeLuaSprite` and friends.
    var previousCallbacks = Lua_helper.callbacks;
    Lua_helper.callbacks = script.api.closures;
    var result:Dynamic = null;
    try
    {
      result = script.call(callback, args);
    }
    catch (e:Dynamic)
    {
      trace(' ERROR '.error() + '[PsychLua] ${script.fileName}.$callback threw: $e');
      reportRuntimeError(script.fileName, callback, Std.string(e));
    }
    Lua_helper.callbacks = previousCallbacks;
    PsychLuaRegistry.leave();

    var elapsedMs:Float = (haxe.Timer.stamp() - t0) * 1000.0;
    if (elapsedMs >= SLOW_CALLBACK_MS)
    {
      var gcCurAfter:Float = 0;
      var gcUseAfter:Float = 0;
      try
      {
        gcCurAfter = cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_CURRENT) / 1048576.0;
        gcUseAfter = cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_USAGE) / 1048576.0;
      }
      catch (e:Dynamic) {}
      fileLog('[probe] slow lua ${script.fileName}.$callback '
        + '${flixel.math.FlxMath.roundDecimal(elapsedMs, 0)}ms '
        + '(gc cur ${flixel.math.FlxMath.roundDecimal(gcCurBefore, 0)}→${flixel.math.FlxMath.roundDecimal(gcCurAfter, 0)}MB, '
        + 'use ${flixel.math.FlxMath.roundDecimal(gcUseBefore, 0)}→${flixel.math.FlxMath.roundDecimal(gcUseAfter, 0)}MB)');
    }
    return result;
  }
  #end

  /**
   * Call a callback and report whether any script returned a stop sentinel.
   *
   * Psych's `*Pre` note callbacks (`goodNoteHitPre`, `opponentNoteHitPre`) let a script return
   * `Function_Stop` to suppress the engine's built-in handling of that note. The first script to do
   * so wins, exactly like `callOnLuas`.
   *
   * @return Whether the built-in handling must be skipped.
   */
  public static function dispatchStop(callback:String, args:Array<Dynamic>):Bool
  {
    // Same split as `call`: a `.hx`-only mod has no Lua script to answer `anyHas`, so both runtimes
    // have to be asked before the engine decides to handle the note itself.
    var luaHandled:Bool = PsychLuaRegistry.anyHas(callback);
    var hxHandled:Bool = HScriptScriptManager.anyHas(callback);

    if (!luaHandled && !hxHandled) return false;

    for (script in _scripts)
    {
      if (script == null || script.closed || !script.has(callback)) continue;

      var result:Dynamic = runScriptCallback(script, callback, args);
      var stopped:Bool = PsychLuaScript.isStopSentinel(result);

      if (stopped) return true;
    }

    if (hxHandled && HScriptScriptManager.dispatchStop(callback, args)) return true;

    return false;
  }

  /* ===================== note lifecycle ===================== */
  /**
   * Give a spawned note its stable Psych index and remember which side owns it.
   *
   * @return The index the note will be addressed by in Psych callbacks and the `notes` group.
   */
  public static function registerSpawnNote(note:Null<NoteSprite>, isPlayer:Bool):Int
  {
    if (note == null) return -1;
    var spawned:NoteSprite = note;

    var existing:Null<Int> = _noteIndex.get(spawned);
    if (existing != null) return existing;

    var index:Int = _spawnedNotes.length;
    _spawnedNotes.push({note: spawned, isPlayer: isPlayer});
    _noteIndex.set(spawned, index);
    return index;
  }

  /**
   * The note at a Psych `notes` group index, or `null` when the slot is empty.
   */
  public static function noteAtIndex(index:Int):Null<NoteSprite>
  {
    if (index < 0 || index >= _spawnedNotes.length) return null;
    return _spawnedNotes[index].note;
  }

  /**
   * How many notes currently live in Psych's combined `notes` group (the spawn count).
   */
  public static function spawnedNoteCount():Int
  {
    return _spawnedNotes.length;
  }

  /**
   * Psych `game.notes.members` 的成员：全部已生成音符（真实 NoteSprite，玩家+对手合并）。
   * BF-31world 等 Psych mod 的 HScript 每帧走 `game.notes.members[N]`，缺这个字段时
   * hscript 拿到 null 再取 `.members` 每帧抛错。
   */
  public static function spawnedNotesCompat():Array<Dynamic>
  {
    var out:Array<Dynamic> = [];
    spawnedNotesCompatInto(out);
    return out;
  }

  /**
   * `spawnedNotesCompat` 的零分配版本：把成员原地写进调用方持有的数组（先整块覆盖，
   * 再把多余旧槽位 pop 掉），供 PlayState 的缓存 wrapper 每帧刷新用。
   * mod 每帧访问 `game.notes` 时若每次都 new 包装+数组，GC 垃圾速率会被显著推高。
   * @return 写入的成员数。
   */
  public static function spawnedNotesCompatInto(out:Array<Dynamic>):Int
  {
    var n:Int = 0;
    for (entry in _spawnedNotes)
    {
      if (entry != null && entry.note != null) out[n++] = entry.note;
    }
    while (out.length > n) out.pop();
    return n;
  }

  /**
   * Psych `game.unspawnNotes` 的成员（按谱面时间排序的待生成条目）。
   */
  public static function unspawnNotesCompat():Array<Dynamic>
  {
    var out:Array<Dynamic> = [];
    unspawnNotesCompatInto(out);
    return out;
  }

  /**
   * `unspawnNotesCompat` 的零分配版本（原地覆盖，语义同上）。
   * @return 写入的成员数。
   */
  public static function unspawnNotesCompatInto(out:Array<Dynamic>):Int
  {
    var n:Int = 0;
    for (entry in _unspawnNotes)
    {
      if (entry != null) out[n++] = entry;
    }
    while (out.length > n) out.pop();
    return n;
  }

  /**
   * 音符是否玩家侧（Psych 的 `note.mustPress` 语义）。
   */
  public static function noteIsPlayer(note:Null<NoteSprite>):Bool
  {
    if (note == null) return false;
    var index:Null<Int> = _noteIndex.get(note);
    if (index == null || index < 0 || index >= _spawnedNotes.length) return false;
    return _spawnedNotes[index].isPlayer;
  }

  /* -------------------- `unspawnNotes` roster -------------------- */
  /**
   * Snapshot every chart note (spawn order) before the song starts, so an `onCreate` walk of
   * Psych's `unspawnNotes` group has something to address even though the sprites do not exist yet.
   */
  public static function buildUnspawnRoster(chartNotes:Null<Array<SongNoteData>>):Void
  {
    _unspawnNotes = [];
    if (chartNotes == null) return;

    // Chart notes are authored in time order, but do not rely on it: Psych's group is spawn order.
    var ordered:Array<SongNoteData> = chartNotes.copy();
    ordered.sort(function(a:SongNoteData, b:SongNoteData):Int
    {
      return a.time < b.time ? -1 : (a.time > b.time ? 1 : 0);
    });

    // Player side is strumline 0 in V-Slice (`0-3` player, `4-7` opponent), which is the *opposite*
    // of the raw Psych chart lanes (`0-3` opponent, `4-7` player). The importer already folded the
    // side into `data`, so `data >= 4` marked every opponent note as `mustPress` - and modcharts
    // that walk `unspawnNotes` for the player's notes (`lakeside.lua#buildPhrases` builds its whole
    // phrase table that way) ended up with the opponent's phrases, pushing the first "player" note
    // from 12s to 48s: the intro never fired, the tutorial's GET READY stayed up for 40 seconds and
    // the singer never sang.
    var playerNotes:Int = 0;
    var firstPlayer:Float = -1;
    var firstOpponent:Float = -1;

    for (data in ordered)
    {
      var mustPress:Bool = data.getMustHitNote();
      if (mustPress)
      {
        playerNotes++;
        if (firstPlayer < 0) firstPlayer = data.time;
      }
      else if (firstOpponent < 0)
      {
        firstOpponent = data.time;
      }

      _unspawnNotes.push({
        data: data,
        isPlayer: mustPress,
        texture: null,
        noAnimation: false,
        overrides: new Map<String, Dynamic>()
      });
    }

    // One line so a "the stage script thinks the song starts at 0:48" report is decidable from the
    // log instead of from the modchart source.
    fileLog('[probe] chart roster: ${_unspawnNotes.length} notes, $playerNotes player, '
      + 'firstPlayer=${Std.int(firstPlayer)}ms, firstOpponent=${Std.int(firstOpponent)}ms');
  }

  /**
   * Number of notes still addressable through `unspawnNotes` (the whole chart at `onCreate`).
   */
  public static function unspawnCount():Int
  {
    return _unspawnNotes.length;
  }

  /**
   * Read a Psych note field off a pre-spawn chart note, the way scripts do in
   * `getPropertyFromGroup('unspawnNotes', i, field)`.
   */
  public static function readUnspawnField(index:Int, field:String):Dynamic
  {
    if (index < 0 || index >= _unspawnNotes.length) return null;
    var entry:PsychUnspawnNote = _unspawnNotes[index];
    var data:SongNoteData = entry.data;

    switch (field)
    {
      case 'noteType':
        return data.kind == null ? '' : data.kind;
      case 'mustPress':
        return entry.isPlayer;
      case 'noteData':
        // Psych's `note.noteData` is the lane alone (0-3); the side lives in `mustPress`. V-Slice
        // stores both in `data` (0-3 player / 4-7 opponent), so unwrap the opponent lanes instead
        // of handing scripts a 4-7 that indexes their arrow tables out of range.
        return data.data % 4;
      case 'isSustainNote':
        return data.length > 0;
      case 'strumTime':
        return data.time;
      case 'sustainLength', 'length':
        return data.length;
      case 'texture':
        return entry.texture;
      case 'noAnimation':
        return entry.noAnimation;
      default:
        // Psych reads any field off a real Note object; returning nil here made hud.lua die on
        // `getPropertyFromGroup('unspawnNotes', i, 'scale.y') + 0.05`. Serve a scripted override
        // first, then a sane default for the FlxSprite fields Psych notes expose.
        if (entry.overrides != null && entry.overrides.exists(field)) return entry.overrides.get(field);
        return defaultUnspawnValue(field);
    }
  }

  /**
   * The value a fresh Psych `Note` would report for `field` before any script touches it.
   */
  static function defaultUnspawnValue(field:String):Dynamic
  {
    return switch (field)
    {
      case 'scale.x', 'scale.y', 'scale', 'multAlpha', 'alpha', 'opacity': 1.0;
      case 'antialiasing', 'visible', 'copyY', 'active': true;
      case 'color', 'rgb': -1; // FNF's white (0xFFFFFFFF as a signed int)
      case 'angle': 0.0;
      case 'offsetX', 'offsetY', 'multColor': 0.0;
      default: null;
    }
  }

  /**
   * Apply a Psych note field write to a pre-spawn chart note.
   *
   * @return `true` when the field is one the roster models; `false` lets the caller warn/ignore.
   */
  public static function writeUnspawnField(index:Int, field:String, value:Dynamic):Bool
  {
    if (index < 0 || index >= _unspawnNotes.length) return true;
    var entry:PsychUnspawnNote = _unspawnNotes[index];

    switch (field)
    {
      // The hurt-note restyle. Remembered here; the matching NoteSprite picks the override up
      // when it spawns (see `textureOverrideFor`).
      case 'texture':
        entry.texture = value == null ? null : Std.string(value);
        return true;
      case 'noAnimation':
        entry.noAnimation = value == true;
        return true;
      // Assigning a custom type lets custom_notetypes scripts react when the note spawns.
      case 'noteType':
        entry.data.kind = value == null ? null : Std.string(value);
        return true;
      // Re-laning / retiming pre-spawn notes is not modelled; accept the write so the script does
      // not abort.
      case 'noteData', 'mustPress', 'isSustainNote', 'strumTime', 'sustainLength', 'length':
        return true;
      default:
        // Psych's unspawnNotes are real sprites: ANY field write succeeds and applies at spawn
        // (hud.lua restyles scale/color/alpha of the whole chart in onCreate). Park it.
        entry.overrides.set(field, value);
        return true;
    }
  }

  /**
   * The texture override a script assigned to the chart note matching these spawn coordinates, or
   * `null` when the note keeps its normal skin.
   */
  public static function textureOverrideFor(noteData:Int, strumTime:Float):Null<String>
  {
    for (entry in _unspawnNotes)
    {
      if (entry.texture != null && entry.data.data == noteData && entry.data.time == strumTime)
      {
        return entry.texture;
      }
    }
    return null;
  }

  /**
   * Replay the fields a script set on the pre-spawn roster (`scale.x/y`, `color`, `alpha`, ...)
   * onto the freshly spawned NoteSprite - the rest of Psych's `Note` construction that the
   * texture override above does not cover.
   */
  static function applySpawnOverrides(note:NoteSprite, noteData:Int):Void
  {
    for (entry in _unspawnNotes)
    {
      if (entry.data.data != noteData || entry.data.time != note.strumTime) continue;
      if (entry.overrides == null) continue;

      for (field in entry.overrides.keys())
      {
        var value:Dynamic = entry.overrides.get(field);
        switch (field)
        {
          case 'scale.x', 'scale':
            if (value != null) note.scale.x = cast value;
          case 'scale.y':
            if (value != null) note.scale.y = cast value;
          case 'color', 'rgb':
            if (value != null) note.color = cast value;
          default:
            try
            {
              Reflect.setProperty(note, field, value);
            }
            catch (e:Dynamic)
            {
            } // Field V-Slice's NoteSprite does not have - drop it, like Psych would not.
        }
      }
      return; // One roster entry per chart note.
    }
  }

  /**
   * Whether a note belongs to the player's strumline.
   *
   * Defaults to `false` (opponent) for a note the registry never saw, which matches how an
   * unrecognised note is treated.
   */
  public static function isPlayerNote(note:Null<NoteSprite>):Bool
  {
    if (note == null) return false;
    var index:Null<Int> = _noteIndex.get(note);
    if (index == null || index < 0 || index >= _spawnedNotes.length) return false;
    return _spawnedNotes[index].isPlayer;
  }

  /**
   * The Psych `noteData` integer for a note: the lane column, always 0-3.
   *
   * Psych 0.6.3 keeps `Note.noteData` as a pure column (`noteColumn = songNotes[1] % 4` at spawn,
   * PlayState.hx#1349) and tracks the side via `mustPress`, so every note callback (`goodNoteHit`,
   * `onSpawnNote`, ...) and `getPropertyFromGroup('notes', i, 'noteData')` hands scripts 0-3.
   * Mods index `playerStrums`/`opponentStrums` with this value directly, so returning the absolute
   * 0-7 chart column here (4-7 for player notes) makes those lookups fall off the 4-member groups
   * and return nil ("attempt to perform arithmetic on a nil value" in Show Time!'s hud.lua).
   */
  public static function psychNoteData(note:NoteSprite, isPlayer:Bool):Int
  {
    return note.direction % 4;
  }

  /**
   * The absolute 0-7 chart column for a note (0-3 opponent, 4-7 player) - the convention
   * `SongNoteData.data` uses, which the internal pre-spawn roster (`buildUnspawnRoster`) is keyed
   * by. This is NOT what scripts see (see `psychNoteData`); it only pairs chart entries with
   * spawned notes for texture overrides and spawn overrides.
   */
  public static function psychChartData(note:NoteSprite, isPlayer:Bool):Int
  {
    var lane:Int = note.direction % 4;
    return isPlayer ? lane + 4 : lane;
  }

  /**
   * The Psych `noteType` string for a note (`note.kind` in V-Slice terms).
   */
  public static function psychNoteType(note:NoteSprite):String
  {
    var kind:Null<String> = note.kind;
    return kind == null ? '' : kind;
  }

  /**
   * The four arguments Psych appends to every per-note callback: index, data, type, sustain.
   */
  static function noteCallbackArgs(note:NoteSprite, isPlayer:Bool):Array<Dynamic>
  {
    return [registerSpawnNote(note, isPlayer), psychNoteData(note, isPlayer), psychNoteType(note), note.isHoldNote];
  }

  /**
   * Psych's `onSpawnNote(index, noteData, noteType, isSustainNote, strumTime)`.
   */
  public static function onSpawnNote(note:Null<NoteSprite>, isPlayer:Bool):Void
  {
    if (!CALLBACKS_ENABLED || note == null) return;

    var index:Int = registerSpawnNote(note, isPlayer);

    // A script may have restyled this chart note through
    // `setPropertyFromGroup('unspawnNotes', i, 'texture', skin)` before it existed; apply the
    // stored override now, before any callback observes the note. The roster is keyed by the
    // absolute 0-7 chart column (see `psychChartData`), not the Psych-visible 0-3 noteData.
    var skinOverride:Null<String> = textureOverrideFor(psychChartData(note, isPlayer), note.strumTime);
    if (skinOverride != null)
    {
      var style = _host?.playState()?.noteStyle;
      if (!PsychNoteSkins.applyToNote(note, skinOverride, style))
      {
        trace(' WARNING '.warning() + '[PsychLua] could not apply note skin "$skinOverride" to a spawned note (atlas not found).');
      }
    }
    applySpawnOverrides(note, psychChartData(note, isPlayer));

    call('onSpawnNote', [index, psychNoteData(note, isPlayer), psychNoteType(note), note.isHoldNote, note.strumTime]);
    // Psych 1.0's `onSpawnNotePost`: same payload, fired once the note is fully set up. Mods that
    // hook it (colour-coding by index, per-note tweening) otherwise never ran at all.
    call('onSpawnNotePost', [index, psychNoteData(note, isPlayer), psychNoteType(note), note.isHoldNote, note.strumTime]);
  }

  /**
   * The pre-hit callbacks Psych fires before the engine resolves a hit.
   *
   * @return `false` when a script returned `Function_Stop` and the built-in hit must be skipped.
   */
  public static function onNotePreHit(note:Null<NoteSprite>, isPlayer:Bool):Bool
  {
    if (!CALLBACKS_ENABLED || note == null) return true;

    var callback:String = isPlayer ? 'goodNoteHitPre' : 'opponentNoteHitPre';
    return !dispatchStop(callback, noteCallbackArgs(note, isPlayer));
  }

  /**
   * The post-hit callbacks Psych fires after the engine has played animations and scored.
   */
  public static function onNotePostHit(note:Null<NoteSprite>, isPlayer:Bool):Void
  {
    if (!CALLBACKS_ENABLED || note == null) return;

    var callback:String = isPlayer ? 'goodNoteHit' : 'opponentNoteHit';
    call(callback, noteCallbackArgs(note, isPlayer));
  }

  /**
   * Psych's `noteMiss(index, noteData, noteType, isSustainNote)`.
   *
   * In Psych this is informational (the miss is already judged by the time it runs), so no
   * cancellation is performed here.
   */
  public static function onNoteMissed(note:Null<NoteSprite>, isPlayer:Bool):Void
  {
    if (!CALLBACKS_ENABLED || note == null) return;

    // Psych 1.0's `noteMissPre` runs before the miss is applied; ours is informational too, but
    // mods that only implement `noteMissPre` (a 1.0-era script) need to be told at all.
    call('noteMissPre', noteCallbackArgs(note, isPlayer));
    call('noteMiss', noteCallbackArgs(note, isPlayer));
  }

  /**
   * Psych's `noteMissPress(direction)`.
   *
   * In Psych this only fires when the `ghostTapping` preference is off and an empty key press is
   * therefore counted as a miss, which maps to V-Slice's *penalizing* ghost miss (the anti-spam
   * branch), never to a harmless empty press. Informational - the penalty is already decided.
   */
  public static function onNoteMissPress(direction:Int):Void
  {
    if (!CALLBACKS_ENABLED) return;

    call('noteMissPress', [Std.int(direction) % 4]);
  }

  /**
   * Psych's `onGhostTap(direction)`.
   *
   * Fires on an empty key press that carries no penalty (the `ghostTapping` preference is on, the
   * Psych default), which maps to V-Slice's no-penalty branch.
   */
  public static function onGhostTap(direction:Int):Void
  {
    if (!CALLBACKS_ENABLED) return;

    call('onGhostTap', [Std.int(direction) % 4]);
  }

  /**
   * Psych's `onStartCountdown()`. A script returning `Function_Stop` suppresses the built-in
   * countdown (the script is then expected to restart it itself, for example after a video).
   *
   * @return Whether the built-in countdown must be skipped.
   */
  public static function onStartCountdown():Bool
  {
    if (!CALLBACKS_ENABLED) return false;

    // While the hook runs, `startVideo()` must know it is an intro video (start the countdown
    // when it finishes). Any other context that is not `onEndSong` defaults to a mid-song overlay.
    _inStartCountdownDispatch = true;
    var stopped:Bool = dispatchStop('onStartCountdown', []);
    _inStartCountdownDispatch = false;
    fileLog('[probe] onStartCountdown stopped=$stopped seenCutscene=$seenCutscene');
    return stopped;
  }

  /**
   * Whether scripts are currently running inside the `onStartCountdown` dispatch.
   */
  public static function isInStartCountdownDispatch():Bool
  {
    return _inStartCountdownDispatch;
  }

  /**
   * Psych's `onCountdownStarted()`, fired once when the countdown begins.
   */
  public static function onCountdownStarted():Void
  {
    if (!CALLBACKS_ENABLED) return;

    call('onCountdownStarted', []);
  }

  /**
   * Psych's `onCountdownTick(tick)`: 0 = 3, 1 = 2, 2 = 1, 3 = GO!.
   */
  public static function onCountdownTick(tick:Int):Void
  {
    if (!CALLBACKS_ENABLED) return;

    fileLog('[probe] onCountdownTick tick=$tick');
    call('onCountdownTick', [tick]);
  }

  /**
   * Psych's `onSongStart()`, fired the moment the song audio actually begins.
   */
  public static function onSongStart():Void
  {
    if (!CALLBACKS_ENABLED) return;

    emitSceneSnapshot();
    call('onSongStart', []);
    call('onStartSong', []);
  }

  /**
   * The spritesheet a live character was actually built from.
   *
   * `frameWidth` alone cannot answer "is this the mod's Guardian or the game's default BF" - both
   * are just a rectangle. This resolves the `CharacterData` the sprite's id points at, so the log
   * line names the asset path the renderer used.
   */
  /**
   * 一条轨道上 receptor 与「滚动中的音符」的实测值，附在 scene snapshot 的同名行后面。
   *
   * 脚本搬动 receptor（`playerStrums[i].x = ...`）或整列透明化（`alpha = 0`）时，音符必须跟着走；
   * 只打印 receptor 看不出音符有没有跟上，所以这里把两边并排打出来：
   * `recX`/`recA` 是四条 receptor 的世界 x 与 alpha，`note` 是屏幕上最靠前的一个音符的 x/alpha。
   * 两者一致 = 跟随生效；`note` 停在旧 x 或旧 alpha = 跟随没跑到。
   */
  static function strumDump(line:Null<funkin.play.notes.Strumline>):String
  {
    if (line == null) return '';

    try
    {
      var recX:StringBuf = new StringBuf();
      var recA:StringBuf = new StringBuf();
      for (receptor in line.strumlineNotes.members)
      {
        if (receptor == null) continue;
        if (recX.length > 0) recX.add(',');
        recX.add(Std.string(flixel.math.FlxMath.roundDecimal(receptor.x, 1)));
        recA.add(Std.string(flixel.math.FlxMath.roundDecimal(receptor.alpha, 2)));
      }

      var noteInfo:String = 'none';
      for (note in line.notes.members)
      {
        if (note == null || !note.alive) continue;
        noteInfo = 'lane=${note.direction} x=${flixel.math.FlxMath.roundDecimal(note.x, 1)}'
          + ' a=${flixel.math.FlxMath.roundDecimal(note.alpha, 2)} base=${flixel.math.FlxMath.roundDecimal(note.baseX, 1)}';
        break;
      }

      return ' recX=[${recX.toString()}] recA=[${recA.toString()}] note(${noteInfo})';
    }
    catch (e:Dynamic)
    {
      return '';
    }
  }

  static function assetPathOf(character:Null<funkin.play.character.BaseCharacter>):String
  {
    if (character == null) return '?';
    try
    {
      final data:Null<funkin.data.character.CharacterData> =
        funkin.data.character.CharacterData.CharacterDataParser.fetchCharacterData(character.characterId);
      return data == null ? 'none' : data.assetPath;
    }
    catch (e:Dynamic)
    {
      return '?';
    }
  }

  /**
   * One compact dump of where the scene actually sits the moment the song starts: camera,
   * character slots, strumline origins and how many Lua sprites are on stage. Written to the log
   * file so a "background missing / characters misplaced" report can be checked against the mod's
   * stage JSON without guessing.
   */
  static function emitSceneSnapshot():Void
  {
    #if sys
    var ps = _host?.playState();
    if (ps == null) return;

    var stage = ps.currentStage;
    var bf = stage?.getBoyfriend();
    var dad = stage?.getDad();
    var gf = stage?.getGirlfriend();
    var playerStrum = ps.playerStrumline;
    var oppStrum = ps.opponentStrumline;

    emit('---- scene snapshot ----');
    emit('stage=${stage?.id ?? '?'} camera=(${flixel.math.FlxMath.roundDecimal(ps.camGame.scroll.x, 1)},${flixel.math.FlxMath.roundDecimal(ps.camGame.scroll.y, 1)}) zoom=${flixel.math.FlxMath.roundDecimal(ps.camGame.zoom, 3)}');
    // Frame/offset/origin alongside the position: the psych slot conversion anchors the sprite's
    // corner through `origin * (1 - scale)`, so with these numbers a mismatch between the on-screen
    // placement and the stage JSON can be recomputed offline without guessing at flixel's math.
    // The character's *identity* next to its numbers: `frame=` only says how big the current
    // frame is, which cannot tell "the mod's atlas failed to load" apart from "the stage fell
    // back to the game's default cast". `id` and `asset` name the data the sprite was built
    // from, so a wrong-looking character can be traced without another debug build.
    if (bf != null)
      emit('bf id=${bf.characterId} asset=${assetPathOf(bf)} pos=(${flixel.math.FlxMath.roundDecimal(bf.x, 1)},${flixel.math.FlxMath.roundDecimal(bf.y, 1)}) scale=${flixel.math.FlxMath.roundDecimal(bf.scale.x, 3)} frame=${bf.frameWidth}x${bf.frameHeight} off=(${flixel.math.FlxMath.roundDecimal(bf.offset.x, 1)},${flixel.math.FlxMath.roundDecimal(bf.offset.y, 1)}) origin=(${flixel.math.FlxMath.roundDecimal(bf.origin.x, 1)},${flixel.math.FlxMath.roundDecimal(bf.origin.y, 1)}) global=(${bf.globalOffsets[0]},${bf.globalOffsets[1]})');
    if (dad != null)
      emit('dad id=${dad.characterId} asset=${assetPathOf(dad)} pos=(${flixel.math.FlxMath.roundDecimal(dad.x, 1)},${flixel.math.FlxMath.roundDecimal(dad.y, 1)}) scale=${flixel.math.FlxMath.roundDecimal(dad.scale.x, 3)} frame=${dad.frameWidth}x${dad.frameHeight} off=(${flixel.math.FlxMath.roundDecimal(dad.offset.x, 1)},${flixel.math.FlxMath.roundDecimal(dad.offset.y, 1)}) origin=(${flixel.math.FlxMath.roundDecimal(dad.origin.x, 1)},${flixel.math.FlxMath.roundDecimal(dad.origin.y, 1)}) global=(${dad.globalOffsets[0]},${dad.globalOffsets[1]})');
    if (gf != null) emit('gf pos=(${flixel.math.FlxMath.roundDecimal(gf.x, 1)},${flixel.math.FlxMath.roundDecimal(gf.y, 1)}) visible=${gf.visible}');
    if (playerStrum != null)
      emit('playerStrums origin=(${flixel.math.FlxMath.roundDecimal(playerStrum.x, 1)},${flixel.math.FlxMath.roundDecimal(playerStrum.y, 1)}) scale=${flixel.math.FlxMath.roundDecimal(playerStrum.strumlineScale?.x ?? 0, 3)}'
        + strumDump(playerStrum));
    if (oppStrum != null)
      emit('opponentStrums origin=(${flixel.math.FlxMath.roundDecimal(oppStrum.x, 1)},${flixel.math.FlxMath.roundDecimal(oppStrum.y, 1)})' + strumDump(oppStrum));

    // Script census: how many callbacks each script exposed, how often it has errored since the
    // song began (a runtime error no longer disables it, but its count tells a "nothing happens"
    // report apart from a "wrong picture" one), and whether it asked to be closed.
    emit('-- script census (${_scripts.length}) --');
    for (script in _scripts)
    {
      if (script == null) continue;
      var errorCount:Null<Int> = _runtimeByScript.get(script.fileName);
      emit('script=${script.fileName} callbacks=${script.callbacks.size()} errors=${errorCount == null ? 0 : errorCount} closed=${script.closed}');
    }

    // Object census: everything each script created and what state it is in the moment the song
    // starts. A background that "did not load" is one of: never created, created but never added,
    // added but invisible, added but frameless (image miss), or on the wrong camera - this dump
    // says which, per tag.
    emit('-- lua objects --');
    for (script in _scripts)
    {
      if (script == null) continue;
      var objs:PsychLuaObjects = script.objects;
      var spriteCount:Int = 0;
      for (_ in objs.sprites)
        spriteCount++;
      var textCount:Int = 0;
      for (_ in objs.texts)
        textCount++;
      if (spriteCount == 0 && textCount == 0) continue;

      var unattached:Array<String> = [];
      var lines:Array<String> = [];
      var shown:Int = 0;

      for (tag => spr in objs.sprites)
      {
        if (!objs.onStage.exists(tag))
        {
          unattached.push(tag);
          continue;
        }

        shown++;
        if (shown <= 999)
        {
          var hasFrames:Bool = spr.frames != null;
          var camCount:Int = 0;
          if (spr.cameras != null) camCount = spr.cameras.length;
          lines.push('  obj=$tag pos=(${flixel.math.FlxMath.roundDecimal(spr.x, 1)},${flixel.math.FlxMath.roundDecimal(spr.y, 1)}) size=${spr.frameWidth}x${spr.frameHeight} vis=${spr.visible} alpha=${flixel.math.FlxMath.roundDecimal(spr.alpha, 2)} gfx=$hasFrames cam=$camCount z=${Std.int(spr.zIndex)}');
        }
      }

      for (tag => txt in objs.texts)
      {
        if (objs.onStage.exists(tag))
          lines.push('  text=$tag pos=(${flixel.math.FlxMath.roundDecimal(txt.x, 1)},${flixel.math.FlxMath.roundDecimal(txt.y, 1)}) vis=${txt.visible} text="${txt.text}"');
      }

      emit('script=${script.fileName} sprites=$spriteCount texts=$textCount onStage=$shown');
      for (line in lines)
        emit(line);
      if (unattached.length > 0) emit('  created-not-added: ${unattached.join(', ')}');
    }

    // `createInstance` objects (starbg backdrops, camera stand-ins, ...) live in the shared
    // variable table rather than any script's sprite registry; a "wrong picture" report often
    // hinges on their zIndex/scale, so list the sprite-shaped ones.
    var instanceLines:Array<String> = [];
    for (name => val in luaVariables)
    {
      if (val == null || !Std.isOfType(val, FlxSprite)) continue;
      if (Std.isOfType(val, flixel.group.FlxSpriteGroup)) continue;
      var spr:FlxSprite = cast val;
      var hasFrames:Bool = spr.frames != null;
      // 舞台归属也要打出来：`inst=g2` 曾经 z=0、不在舞台上，界面上只是「角色不显示」，
      // 没有这一列就只能猜是数据坏了还是层被压住。
      final onStageIdx:Int = (ps.currentStage?.members.indexOf(spr) ?? -1);
      instanceLines.push('  inst=$name pos=(${flixel.math.FlxMath.roundDecimal(spr.x, 1)},${flixel.math.FlxMath.roundDecimal(spr.y, 1)}) size=${spr.frameWidth}x${spr.frameHeight} scale=${flixel.math.FlxMath.roundDecimal(spr.scale.x, 2)} vis=${spr.visible} alpha=${flixel.math.FlxMath.roundDecimal(spr.alpha, 2)} gfx=$hasFrames z=${Std.int(spr.zIndex)} stageIdx=$onStageIdx');
    }
    if (instanceLines.length > 0)
    {
      emit('-- lua instances (createInstance / setVar sprites) --');
      for (line in instanceLines)
        emit(line);
    }
    #end
  }

  /**
   * Psych's `onEndSong()`. A script returning `Function_Stop` keeps the song running (used to play
   * an outro cutscene before the results screen). The script sets `seenCutscene` itself.
   *
   * @return Whether the built-in song end must be skipped.
   */
  public static function onEndSong():Bool
  {
    if (!CALLBACKS_ENABLED) return false;

    // While `onEndSong` scripts run, `startVideo()` must know it is an outro video (the song
    // should end when the video finishes) rather than an intro one (countdown starts instead).
    // `songEnding` stays `true` afterwards so a video started later (timer callback, `onEndSong`
    // scheduled tween) still ends the song, matching Psych's persistent `endingSong`.
    _inEndSongDispatch = true;
    songEnding = true;
    var stopped:Bool = dispatchStop('onEndSong', []);
    _inEndSongDispatch = false;
    if (stopped) seenCutscene = true;
      // Psych resets `seenCutscene` in `endSong()` (source-p PlayState.hx:2427), so the NEXT play of
      // this song shows its intro cutscene again. A stopped end (outro cutscene) re-enters `endSong`
    // once the video finishes and resets it then.
    else
      seenCutscene = false;
    return stopped;
  }

  /**
   * Whether scripts are currently running inside the `onEndSong` dispatch.
   */
  public static function isInEndSongDispatch():Bool
  {
    return _inEndSongDispatch;
  }

  /**
   * Psych's `onGameOver`, fired just before the game-over screen opens.
   *
   * @return `true` when a script returned `Function_Stop` to take over the screen itself.
   */
  public static function onGameOver():Bool
  {
    if (!CALLBACKS_ENABLED) return false;

    return dispatchStop('onGameOver', [false]);
  }

  /**
   * Psych's `onGameOverStart()`: the game-over screen is opening right now.
   *
   * Distinct from {@link onGameOver}, which asks whether a script wants to replace the screen and
   * therefore runs *before* it. `onGameOverStart` is the plain notification Psych fires from
   * `PlayState.gameOverStart()`, and mods use it to build their own death presentation on top of
   * the vanilla one - `lakeside.lua` draws a whole custom "PERDISTE" screen here, so without this
   * call dying on that song fell back to the stock screen with none of the mod's staging.
   *
   * It is announced in `GameOverSubState.create()` rather than in `PlayState.moveToGameOver()` so
   * it only fires when the screen actually appears (a script that stopped `onGameOver` never
   * reaches it).
   */
  public static function onGameOverStart():Void
  {
    if (!CALLBACKS_ENABLED) return;

    // Psych sets `inGameOver` the moment the death screen opens (GameOverSubstate.hx:85). Our
    // per-frame publishGlobals() runs from PlayState.update(), which is suspended as soon as the
    // game-over substate opens - so without this the global stays false forever. Scripts that
    // self-close on death (e.g. trampoline's camera.lua: `if inGameOver then close() end`) then
    // keep ticking through onGameOverUpdate() against a bf that was popped off the stage, and the
    // piled-up nil errors tear through the LuaJIT C boundary.
    //
    // Setting the pool value is not enough: the per-script push lives inside publishGlobals(),
    // which no longer runs while the substate is up, so push `inGameOver` to every live script here.
    if (_globalIndex.count() > 0)
    {
      _g('inGameOver').value = true;
      for (script in _scripts)
      {
        if (script == null || script.closed) continue;
        script.setGlobal('inGameOver', true);
      }
    }

    call('onGameOverStart', []);
  }

  /**
   * The per-frame tick scripts would normally get from `PlayState.update()`.
   *
   * Psych scripts keep animating whatever they drew for the death screen while it is up
   * (`lakeside.lua` builds a whole custom "PERDISTE" screen in `onGameOverStart` and steps it from
   * `onUpdate`), but the game-over substate suspends the PlayState that would have dispatched it.
   *
   * @param elapsed Seconds since the previous frame.
   */
  public static function onGameOverUpdate(elapsed:Float):Void
  {
    if (!CALLBACKS_ENABLED) return;

    call('onUpdate', [elapsed]);
    call('onUpdatePost', [elapsed]);
  }

  /**
   * Psych's `onMoveCamera(target)`: the camera was pointed at `boyfriend`, `dad` or `gf`.
   *
   * Fired from the song event that does the moving, which is the same place Psych's
   * `Camera Follow Pos` event ends up.
   *
   * @param target Who the camera is now following.
   */
  public static function onMoveCamera(target:String):Void
  {
    if (!CALLBACKS_ENABLED) return;

    call('onMoveCamera', [target]);
  }

  /**
   * Whether any loaded script implements one of Psych's raw-key callbacks.
   *
   * The keyboard diff in `PlayState` is skipped entirely when this is false, so a mod that does not
   * use them pays nothing per frame.
   */
  public static function wantsRawKeyCallbacks():Bool
  {
    if (!CALLBACKS_ENABLED) return false;

    // Only the 1.0 spellings are raw keyboard. `onKeyPress`/`onKeyRelease` look like aliases but are
    // a different callback entirely - see {@link onLanePressed}.
    return PsychLuaRegistry.anyHas('onKeyPressed') || PsychLuaRegistry.anyHas('onKeyReleased');
  }

  /**
   * Turn a flixel key id into the name a Psych script compares against (`'a'`, `'space'`, `'left'`).
   *
   * @param id The key.
   * @return The lowercase name, or `null` for keys Psych never reports (`NONE`, `ANY`).
   */
  public static function rawKeyName(id:Null<flixel.input.keyboard.FlxKey>):Null<String>
  {
    if (id == null || id == flixel.input.keyboard.FlxKey.NONE || id == flixel.input.keyboard.FlxKey.ANY) return null;

    var name:Null<String> = flixel.input.keyboard.FlxKey.toStringMap.get(id);
    return name == null ? null : name.toLowerCase();
  }

  /**
   * Psych 1.0's `onKeyPressed(key)`: a raw key went down. See {@link onRawKeyName} for the spelling
   * of `key`.
   *
   * @param key The lowercase key name.
   */
  public static function onRawKeyPressed(key:String):Void
  {
    if (!CALLBACKS_ENABLED) return;

    call('onKeyPressed', [key]);
  }

  /**
   * Psych 1.0's `onKeyReleased(key)`: a raw key was let go.
   *
   * @param key The lowercase key name.
   */
  public static function onRawKeyReleased(key:String):Void
  {
    if (!CALLBACKS_ENABLED) return;

    call('onKeyReleased', [key]);
  }

  /**
   * Psych 0.6.3's `onKeyPressPre(lane)`: may return `Function_Stop` to swallow the press.
   *
   * This is how mods lock the note keys during a cutscene or while their own menu is open - the
   * press never reaches judging (`source-p/states/PlayState.hx:2712`).
   *
   * @param lane Which of the four player lanes (0 = left, 3 = right).
   * @return `true` when a script took the press over and the engine must ignore it.
   */
  public static function onLanePrePressed(lane:Int):Bool
  {
    if (!CALLBACKS_ENABLED) return false;

    return dispatchStop('onKeyPressPre', [lane]);
  }

  /**
   * Psych 0.6.3's `onKeyReleasePre(lane)`: may return `Function_Stop` to swallow the release.
   *
   * @param lane Which of the four player lanes (0 = left, 3 = right).
   * @return `true` when a script took the release over.
   */
  public static function onLanePreReleased(lane:Int):Bool
  {
    if (!CALLBACKS_ENABLED) return false;

    return dispatchStop('onKeyReleasePre', [lane]);
  }

  /**
   * Psych 0.6.3's `preUpdateScore(miss)`: may return `Function_Stop` to take the score display over.
   *
   * The score value itself has already moved by the time this runs (Psych behaves the same way) -
   * stopping here only means the engine will not rewrite its own score text, which is exactly what
   * a mod drawing the score itself wants.
   *
   * @param miss Whether this update came from a miss.
   * @return `true` when a script took the display over.
   */
  public static function preUpdateScore(miss:Bool):Bool
  {
    if (!CALLBACKS_ENABLED) return false;

    return dispatchStop('preUpdateScore', [miss]);
  }

  /**
   * Psych 0.6.3's `onKeyPress(lane)`: the player pressed a note key.
   *
   * **Not** a keyboard callback, despite the name - `source-p/states/PlayState.hx:2766` passes the
   * strum lane index (0-3), and it fires whether or not a note was there. The similarly named
   * `onKeyPressed` is the raw-keyboard one (1.0).
   *
   * @param lane Which of the four player lanes (0 = left, 3 = right).
   */
  public static function onLanePressed(lane:Int):Void
  {
    if (!CALLBACKS_ENABLED) return;

    call('onKeyPress', [lane]);
  }

  /**
   * Psych 0.6.3's `onKeyRelease(lane)`: the player let go of a note key.
   *
   * @param lane Which of the four player lanes (0 = left, 3 = right).
   */
  public static function onLaneReleased(lane:Int):Void
  {
    if (!CALLBACKS_ENABLED) return;

    call('onKeyRelease', [lane]);
  }

  /**
   * Psych's `onGameOverConfirm(retry)`: the player picked retry (`true`) or quit to menu.
   */
  public static function onGameOverConfirm(retry:Bool):Void
  {
    if (!CALLBACKS_ENABLED) return;

    call('onGameOverConfirm', [retry]);
  }

  /**
   * Fire a song event at the scripts: Psych's `onEvent`, plus the event's own script.
   *
   * Psych starts `custom_events/<event>.lua` the moment it first sees an event of that name and
   * then forwards the event to Lua, which is how a Psych modchart works at all - a mod ships one
   * script per custom event and that script's `onEvent` is the event's implementation. The script
   * is started lazily rather than up front because the chart is the only place the names are
   * known.
   *
   * @param name The event name.
   * @param value1 The first value, as the string Psych passes.
   * @param value2 The second value.
   * @param time When the event fires, in milliseconds.
   */
  public static function onEvent(name:Null<String>, value1:Null<String>, value2:Null<String>, time:Float):Void
  {
    if (!CALLBACKS_ENABLED) return;
    if (name == null || name.length == 0) return;

    ensureEventScript(name);

    call('onEvent', [name, value1 ?? '', value2 ?? '', time]);
  }

  /**
   * Start the script which implements one event, the first time that event is seen.
   *
   * @param name The event name, which is also the script's file name.
   * @return The script which was started, or `null` when the mod does not ship one.
   */
  public static function ensureEventScript(name:String):Null<PsychLuaScript>
  {
    var trimmed:String = StringTools.trim(name);
    if (trimmed.length == 0) return null;

    // Built-in events are handled natively by `PsychEventBridge`; Psych silently skips their
    // missing Lua, so do the same instead of logging a MISSING line every song.
    if (PsychEventBridge.isBuiltin(trimmed)) return null;

    // Remember the attempt, not the result: an event without a script would otherwise re-scan the
    // filesystem on every single fire.
    if (_eventScripts.exists(trimmed)) return null;
    _eventScripts.set(trimmed, true);

    var relative:String = 'custom_events/$trimmed.lua';
    var script:Null<PsychLuaScript> = loadScript(relative);

    // Mods do not always match the casing of their own event names.
    if (script == null)
    {
      var actual:Null<String> = matchFileNameCaseInsensitive('custom_events', '$trimmed.lua');
      if (actual != null) script = loadScript('custom_events/$actual');
    }

    if (script == null) return null;

    script.setHost(_host);
    add([script]);

    // Psych "starts" an event script properly when the event first fires: its globals exist and
    // `onCreate`/`onCreatePost` run before `onEvent` is forwarded. Without this, the lazy script
    // observed `curStep`/`curBeat` as nil (Lyrics.lua died on `curStep + 1`) and any text/sprite
    // its `onCreate` builds - its subtitle texts in this mod - was never created, so every later
    // `setTextString` hit "this is not a text object".
    if (CALLBACKS_ENABLED)
    {
      var state:Null<PlayState> = _host?.playState();
      publishGlobals(state, state?.psychMustHitSection() ?? true, state?.psychGfSection() ?? false);
      script.call('onCreate', []);
      script.call('onCreatePost', []);
    }
    return script;
  }

  /**
   * Find the real spelling of a file name in one of the mods' folders.
   *
   * @param folder The mod-relative folder.
   * @param fileName The name to look for, compared ignoring case.
   * @return The name as it is on disk, or `null` when the folder has nothing like it.
   */
  static function matchFileNameCaseInsensitive(folder:String, fileName:String):Null<String>
  {
    for (name in PsychMods.listFiles(folder, '.lua', true))
    {
      if (name == null) continue;
      if (name.toLowerCase() == fileName.toLowerCase()) return name;
    }

    return null;
  }

  /**
   * Load the global `scripts/*.lua` files of every Psych mod and register their callbacks.
   *
   * Psych runs these in every state, not just during a song, so they are loaded once at boot and
   * kept for the whole session; `beginForSong()` adds the per-song scripts on top.
   */
  public static function loadGlobals(?host:Null<PsychLuaHost> = null):Void
  {
    var loaded:Array<PsychLuaScript> = loadGlobalScripts();
    trace('[PsychLua] globals loaded: ${loaded.length}');
    setLoaded(loaded);

    // Bind the globals to the song before their `onCreate` runs, so a global script created
    // mid-game can already resolve the playstate. 注意 `onCreatePost` 不在这里发：它是
    // `PlayState.create()` 末尾的事，见下面那段注释。At boot there is no host and they simply
    // run unbound.
    if (host != null)
    {
      for (script in loaded)
      {
        if (script != null && !script.closed) script.setHost(host);
      }
      _host = host;
    }

    // The scripts' `onCreate` is only fired when callbacks are enabled. See `CALLBACKS_ENABLED`:
    // the Lua plumbing and per-script API routing are done, but the freeze-on-song-start still
    // needs an in-game root-cause before we turn this on for real.
    if (CALLBACKS_ENABLED)
    {
      // Publish before `onCreate`: every global gets a safe default (`playbackRate` 1, the real
      // screen size, ...) even outside a song, so reading one in `onCreate` (for example
      // `0.0001 / playbackRate`) does not hit `nil` and abort the callback on its first line.
      var state:Null<PlayState> = host?.playState();
      publishGlobals(state, state?.psychMustHitSection() ?? true, state?.psychGfSection() ?? false);
      call('onCreate', []);

      // `onCreatePost` 绝不能在这里跑。`loadGlobals()` 是启动时调的（`InitState`、探针脚本都
      // 不传 host），此刻根本没有 PlayState：`boyfriend()`/`dad()`/`gf()` 全是 null，
      // `getProperty('boyfriend.y')` 返回 nil，第一条 `- 90` 就把整个回调打断。
      // `trampoline O_O/scripts/trampoline.lua:162` 就是这样在开机时空炸一次，等到进歌
      // `dispatchOnCreatePost()` 再跑一次才补出弹床 —— 日志里「报错但物体还在」的怪现象。
      // Psych 也只在 `PlayState.create()` 末尾（`callOnScripts('onCreatePost')`）发这一次，
      // 那边全局脚本的 onCreatePost 同样是每首歌跑一遍，由 `dispatchOnCreatePost` 覆盖。
    }
    else
    {
      trace('[PsychLua] callbacks registered (script callbacks disabled; set CALLBACKS_ENABLED = true after the freeze is root-caused)');
    }
  }

  /**
   * Load every script a song needs, bind them to the game and run their `onCreate`.
   *
   * The global scripts stay loaded: Psych keeps them running for the whole session.
   *
   * @param songId The song being played.
   * @param stageId The stage it plays on.
   * @param characterIds The characters taking part.
   * @param eventKinds The event kinds used by the chart.
   * @param noteKinds The note kinds used by the chart.
   * @param host The gameplay the scripts will drive.
   */
  public static function beginForSong(songId:Null<String>, stageId:Null<String>, characterIds:Array<String>, eventKinds:Array<String>,
      noteKinds:Array<String>, host:Null<PsychLuaHost>):Void
  {
    // Work out which mod the song came from before anything is looked up: Psych's `Paths.modFolders`
    // searches that mod first, and the whole point of the order is that a mod wins over the shared
    // `mods/` folder. It also decides which folders `loadGlobalScripts()` may scan, so it has to
    // precede every file lookup below.
    PsychMods.applyCurrentModForSong(songId);
    _host = host;

    // 本曲的「脚本选择」清单必须在**任何一次** loadScript 之前生效，否则第一批脚本已经按
    // 默认规则加载完了。`PsychShader.clear()` 一起做：那份缓存只按名字索引，上一首歌的
    // 覆盖会串到这一首（同名 shader 是常态）。
    SongScriptPlan.begin(songId, PsychMods.currentMod());
    PsychShader.clear();

    // 指定的 shader 立刻读一遍：`initLuaShader()` 是按需加载的，没有脚本请求的名字
    // 原本连文件都不会被读，玩家看到的就是「选了没反应」。读失败也会写进日志。
    var shaderReady:Int = PsychShader.preloadSelected();

    // 把清单状态写进加载报告。玩家说「在脚本选择里改了、进歌没反应」时，这一行直接分开
    // 两种可能：清单没读到（PLAN-OFF / 计数全是 0），还是读到了但运行时没查（计数对、行为不对）。
    var planStats:{muted:Int, extra:Int, shaders:Int, bound:Int} = SongScriptPlan.stats();
    var planKey:Null<String> = SongScriptPlan.activeKey();
    var shaderBrief:String = planStats.shaders == 0 ? '' : ' [${SongScriptPlan.describeShaders()}]';
    reportLua(SongScriptPlan.isActive() ? 'PLAN' : 'PLAN-OFF', '脚本选择清单 ${planKey == null ? '（未激活）' : planKey}',
      '关闭 ${planStats.muted} · 追加 ${planStats.extra} · Shader 指定 ${planStats.shaders}（预读成功 $shaderReady）· 画面绑定 ${planStats.bound}$shaderBrief');


    // Psych's built-in 'Alt Animation' note type. V-Slice plays `sing<dir>-alt` when the note's
    // kind carries an 'alt' suffix; Show Time!'s chart has 17 of these notes, so map the kind
    // onto a suffix-carrying NoteKind once per session (idempotent).
    if (!funkin.play.notes.notekind.NoteKindManager.noteKinds.exists('Alt Animation'))
    {
      funkin.play.notes.notekind.NoteKindManager.noteKinds.set('Alt Animation',
        new funkin.play.notes.notekind.NoteKind('Alt Animation', "Psych's Alt Animation note type (plays the -alt sing animation).", null, [], false, 'alt'));
    }

    // Psych builds its script set fresh for every PlayState: the global scripts of the current
    // song's mod (and of `runsGlobally` mods), then the song's own scripts. Scripts from any other
    // enabled mod never appear, and a previous song's Lua variables cannot bleed into this one.
    // Close everything still held from boot or from the previous song.
    for (script in _scripts.copy())
    {
      if (script == null) continue;
      script.close();
      _scripts.remove(script);
    }

    // The `.hx` runtime is rebuilt per song for the same reason: a previous song's script must not
    // see this one's callbacks, and its hoisted top-level variables must not survive either.
    HScriptScriptManager.dispose();
    // Fresh toast budget for the new song - a mod that broke last time gets to say so again.
    ScriptErrorNotifier.resetForSong();

    // Every event starts its own script once per song, so this list is per song too.
    _eventScripts.clear();
    clearSpawnedNotes();
    // Psych keeps `seenCutscene` across PlayState rebuilds (restartSong / death retry) and only
    // resets it in `endSong()` - resetting here would trap intro-cutscene mods that restart the
    // song after the video in an endless `onStartCountdown` -> restartSong loop.
    songEnding = false;
    gameOverOverrides.clear();
    _loadReport.resize(0);
    _loadReportPrinted = false;
    _runtimeCounts.clear();
    _runtimeByScript.clear();
    luaVariables.clear();
    clearGlobalObjects();
    closeCustomSubstate();
    // 新一局要重新采样 receptor 的静止位置（`defaultPlayerStrumX0..3`）。
    _strumDefaultsPublished = false;

    // Snapshot the chart before any note spawns, so an `onCreate` walk of `unspawnNotes` sees the
    // whole chart (restyling hurt notes etc.). Must precede the `onCreate` dispatch below.
    buildUnspawnRoster(host?.playState()?.currentChart?.notes);

    // Globals first (Psych starts them in PlayState before the stage scripts), then the song's own
    // scripts on top.
    var globals:Array<PsychLuaScript> = loadGlobalScripts();
    var songs:Array<PsychLuaScript> = loadSongScripts(songId, stageId, characterIds, eventKinds, noteKinds);
    var loaded:Array<PsychLuaScript> = globals.concat(songs);

    // Codename's `.hx` scripts, from the same song/stage/character/note/event inputs. They are a
    // separate runtime, so they are loaded separately; `call('onCreate')` below reaches both.
    HScriptScriptManager.loadSongScripts(songId, stageId, characterIds, eventKinds, noteKinds);

    for (script in loaded)
    {
      script.setHost(host);
      _scripts.push(script);
    }

    refreshCallbacks();

    // `onCreate` runs here, inside the load, i.e. *before* `PlayState.update()` has had its first
    // chance to publish globals. Publish them now or every value a stage/song script reads at
    // creation time (`playbackRate`, `screenWidth`, `difficulty`, ...) is still `nil`; the stage
    // script `inn.lua` dies on `0.0001 / playbackRate` for exactly this reason.
    if (CALLBACKS_ENABLED)
    {
      var state:Null<PlayState> = _host?.playState();
      publishGlobals(state, state?.psychMustHitSection() ?? true, state?.psychGfSection() ?? false);

      // One-shot readback: pull a published global back out of the first live script's state so a
      // "globals are all nil" regression shows up as `screenWidth=nil` here instead of as a wall
      // of per-script arithmetic errors to reverse-engineer.
      var check:Null<PsychLuaScript> = null;
      for (s in _scripts)
      {
        if (s != null && !s.closed)
        {
          check = s;
          break;
        }
      }
      if (check != null)
      {
        llua.Lua.getglobal(check.state, 'screenWidth');
        var tn:String = llua.Lua.typename(check.state, llua.Lua.type(check.state, -1));
        llua.Lua.pop(check.state, 1);
        emit('[probe] post-publish readback on ${check.fileName}: screenWidth=$tn');
      }

      call('onCreate', []);
      // `onCreatePost` deliberately does NOT fire here. `beginForSong()` runs from `loadStage()`,
      // while `PlayState.create()` is still in the middle of building the HUD (healthBar/scoreTxt/
      // timeBar/icons), the strumlines and the camera - Psych fires `onCreatePost` at the *end* of
      // `create()`, right before the countdown (see `source-p/states/PlayState.hx`). Firing it
      // here made every HUD `setProperty` in `data/<song>/hud.lua`-style scripts miss their target
      // and left the characters/camera at their defaults. `PlayState` calls
      // `dispatchOnCreatePost()` once the state is fully built.
    }

    // Everything up to and including `onCreate` has now been attempted; dump the per-song report
    // so "which scripts actually loaded" is one grep instead of a guessing game.
    printLuaReport();
    _loadReportPrinted = true;
  }

  /**
   * Fire `onCreatePost` on every loaded script.
   *
   * Called by the `PlayState` at the end of `create()`, after the HUD, the characters, the
   * strumlines and the camera exist but before the countdown starts - the same point Psych
   * dispatches it from (`callOnScripts('onCreatePost')` in `PlayState.create()`).
   */
  public static function dispatchOnCreatePost():Void
  {
    if (!CALLBACKS_ENABLED) return;

    // `.hx`（含 MicroMod 的 `hxc/`）不在 Lua 注册表里，所以「没有 Lua 脚本」不等于「没人要实现
    // 这个回调」。只装了 hxc 的模组曾经在这里被整体跳过：`onCreate` 能跑、`onCreatePost` 永远
    // 不来，看起来像「回调一半能用」。
    final hxHandled:Bool = HScriptScriptManager.anyHas('onCreatePost');
    if (_scripts.length == 0 && !hxHandled) return;

    var state:Null<PlayState> = _host?.playState();
    preloadEventImages(state);
    publishGlobals(state, state?.psychMustHitSection() ?? true, state?.psychGfSection() ?? false);
    call('onCreatePost', []);
    emitCameraDump();
  }

  /**
   * Pre-decode every image a chart event will show mid-song.
   *
   * Psych event scripts load their art synchronously when the event fires - `Image Flash` does
   * `makeLuaSprite('image', value1)`, `bgchange` does `makeLuaSprite(value2, value1)` - and
   * decoding a fullscreen PNG on hxcpp takes on the order of a second. A jumpscare-heavy chart
   * therefore froze the game for ~1s every ~1.5s of song time while the update/draw/Lua probes
   * all read normal. Decoding once here, during song setup where a hitch is invisible, leaves
   * `FlxG.bitmap`'s cache warm so the mid-song `loadGraphic` becomes a cache hit.
   *
   * The kind list covers the image-path-bearing event names seen in Psych mods; unknown kinds are
   * simply not preloaded, and missing art logs when the event actually fires.
   */
  static function preloadEventImages(state:Null<PlayState>):Void
  {
    var events:Null<Array<SongEventData>> = state?.currentChart?.events;
    if (events == null || events.length == 0) return;

    var loaded:Int = 0;
    var seen:Map<String, Bool> = [];
    for (event in events)
    {
      var kind:String = event.eventKind ?? '';
      var rawImage:Null<String> = switch (kind.toLowerCase())
      {
        case 'image flash', 'bgchange': psychEventValue(event, 'value1');
        default: null;
      };
      if (rawImage == null || rawImage.length == 0) continue;
      if (seen[rawImage] == true) continue;
      seen[rawImage] = true;

      var resolved:Null<String> = PsychLuaApi.resolveImagePath(rawImage);
      if (resolved == null) continue;

      try
      {
        FlxG.bitmap.add(funkin.Paths.image(resolved));
        loaded++;
      }
      catch (e:Dynamic)
      {
        // Missing art logs through makeLuaSprite when the event actually fires.
      }
    }
    if (loaded > 0) fileLog('[probe] preloaded $loaded event image(s) from ${events.length} chart event(s)');
  }

  /**
   * Read one `{value1, value2}` payload member off an imported Psych chart event.
   *
   * `FNFLegacyImporter.rebuildEventData` stores every Psych event as
   * `new SongEventData(time, name, {value1: ..., value2: ...})`, so the values sit in the event's
   * `value` Dynamic rather than typed fields.
   */
  static function psychEventValue(event:SongEventData, key:String):Null<String>
  {
    var data:Dynamic = event.value;
    if (data == null) return null;

    var raw:Dynamic = Reflect.field(data, key);
    return raw == null ? null : Std.string(raw);
  }

  /**
   * Dump the live camera list right after `onCreatePost`: mods (e.g. show-time's hud.lua) remove
   * and re-insert cameras and insert opaque-looking plain `FlxCamera`s, so a "screen is black"
   * report needs the actual order, geometry, visibility, bgColor alpha and fade/flash alpha per
   * camera instead of guesses.
   */
  @:access(flixel.FlxCamera)
  static function emitCameraDump():Void
  {
    #if sys
    try
    {
      emit('-- camera dump --');
      var idx:Int = 0;
      for (cam in FlxG.cameras.list)
      {
        if (cam == null)
        {
          emit('cam[$idx] = null');
          idx++;
          continue;
        }
        var bg:Int = cam.bgColor;
        var bgAlpha:Float = cam.bgColor.alphaFloat;
        var fadeA:Float = cam._fxFadeAlpha;
        var fadeIn:Bool = cam._fxFadeIn;
        var flashA:Float = cam._fxFlashAlpha;
        var cls:String = Type.getClassName(Type.getClass(cam)) ?? '?';
        emit('cam[$idx] $cls pos=(${flixel.math.FlxMath.roundDecimal(cam.x, 1)},${flixel.math.FlxMath.roundDecimal(cam.y, 1)}) size=${Std.int(cam.width)}x${Std.int(cam.height)} vis=${cam.visible} exists=${cam.exists} active=${cam.active} zoom=${flixel.math.FlxMath.roundDecimal(cam.zoom, 3)} bg=0x${StringTools.hex(bg, 8)} bgAlpha=${flixel.math.FlxMath.roundDecimal(bgAlpha, 2)} fadeA=${flixel.math.FlxMath.roundDecimal(fadeA, 2)} fadeIn=$fadeIn flashA=${flixel.math.FlxMath.roundDecimal(flashA, 2)}');
        idx++;
      }
    }
    catch (e:Dynamic)
    {
      fileLog('[probe] camera dump failed: $e');
    }
    #end
  }

  /**
   * Re-layer the sprites scripts added, because the characters have now joined the stage.
   *
   * Called by the `PlayState` once it has added the cast: a stage script runs while the stage is
   * being built, so at that point the script's sprites could only be placed against whatever the
   * stage already had.
   */
  public static function retierSprites():Void
  {
    _host?.retierSprites();
  }

  /**
   * Whether a script came from a mod's global `scripts/` folder.
   */
  static function isGlobal(script:PsychLuaScript):Bool
  {
    if (script == null || script.path == null) return false;

    // Paths may use either separator depending on the platform.
    return script.path.indexOf('/scripts/') >= 0 || script.path.indexOf('\\scripts\\') >= 0;
  }

  /**
   * Shut every script down and clear the loaded set.
   */
  public static function destroy():Void
  {
    // `PlayState.destroy()` runs us after `performCleanup()` has already destroyed the vocals
    // group, so routing the close through `PlayState.closeSubState` would run its resume logic
    // over dead objects (Null Object Reference in `vocals.forEach`) and kill the state switch
    // mid-way - the next song then never gets created and the player is left on a black screen.
    // Detach directly instead; `substate.close()` still fires `onCustomSubstateDestroy` on the
    // scripts below (they close after this), which is the notification Psych gives them.
    var openSubstate:Null<PsychCustomSubstate> = customSubstate;
    customSubstate = null;
    if (openSubstate != null)
    {
      try
      {
        openSubstate.close();
      }
      catch (e:Dynamic)
      {
      }
    }
    // Surface any runtime errors which happened mid-song (onUpdate & co) before the state is torn
    // down and their traces scroll away.
    printLuaReport(true);
    for (script in _scripts)
    {
      if (script == null) continue;
      script.close();
    }

    _scripts = [];
    HScriptScriptManager.dispose();
    _eventScripts.clear();
    clearSpawnedNotes();
    _host = null;
    // Shaders belong to the song which loaded them; a script from the next song has to ask for them
    // again, and the cache would otherwise keep the previous mod's sources alive forever.
    PsychShader.clear();
    PsychLuaRegistry.setScripts([]);
  }

  /**
   * Drop the per-song note registry.
   */
  static function clearSpawnedNotes():Void
  {
    _spawnedNotes = [];
    _unspawnNotes = [];
    _noteIndex.clear();
  }

  /* ===================== loading ===================== */
  /**
   * Read and run one script, relative to a mod's asset root.
   *
   * @param relative The path inside the mod, using forward slashes.
   * @return The script, or `null` when no mod ships the file or it failed to run.
   */
  /**
   * Is this the id of a built-in vanilla stage (not one shipped by a mod)?
   *
   * Vanilla stages store their scripts as HScript `.hxc` under `data/stages/`, so a missing
   * `stages/<id>.lua` for them is expected and must not pollute the load report.
   */
  static function isBuiltinVanillaStage(stageId:String):Bool
  {
    #if sys
    var registry:funkin.data.stage.StageRegistry = funkin.data.stage.StageRegistry.instance;
    return registry.hasEntry(stageId) && !registry.isModStage(stageId);
    #else
    return false;
    #end
  }

  public static function loadScript(relative:String, ?silentWhenMissing:Bool = false):Null<PsychLuaScript>
  {
    #if sys
    var found:Null<
      {path:String, mod:String}> = resolveScript(relative);
    if (found == null)
    {
      // `data/script.lua` is an optional Psych convention the engine always probes; a missing
      // one is the normal case (the same is true of the built-in event/note types, which are
      // filtered before reaching here), so probing it silently keeps the report meaningful.
      // Built-in vanilla stage Lua is another such case - see isBuiltinVanillaStage().
      if (silentWhenMissing != true && relative != 'data/script.lua')
      {
        reportLua('MISSING', relative, '文件不存在（没有任何 mod / mods 根目录提供）');
      }
      return null;
    }

    // 玩家在「本曲脚本选择」里关掉了它：文件还在，只是这首歌不要它。
    // 报告里给单独的状态（MUTED），别混进 MISSING —— 那会让人以为文件丢了。
    if (SongScriptPlan.isMuted(found.path))
    {
      trace('[PsychLua] Skipped "$relative" (关闭于本曲脚本选择)');
      reportLua('MUTED', relative, '被本曲脚本选择关闭');
      return null;
    }

    return loadAbsolute(found.path, relative);
    #else
    return null;
    #end
  }

  /**
   * 按**绝对路径**加载一个 Lua 脚本。
   *
   * `loadScript()` 只能走 Psych 的搜索顺序（当前 mod → `runsGlobally` → mods 根），而「脚本选择」
   * 允许把**别的模组**的文件挂到这首歌上 —— 那个 mod 未必在搜索范围内，所以需要一条按路径直读的入口。
   *
   * @param path 绝对路径。
   * @param displayRelative 报告 / 日志里显示的名字；不传就用路径本身。
   */
  public static function loadAbsolute(path:String, ?displayRelative:Null<String>):Null<PsychLuaScript>
  {
    #if sys
    if (path == null || path.length == 0) return null;

    final label:String = displayRelative == null ? path : displayRelative;

    try
    {
      var source:String = sys.io.File.getContent(path);
      // Lua 5.1 的 lexer 也不要 BOM：会报 `unexpected symbol near '\239'`，同样是「整份脚本
      // 一行都不跑」。和 `PsychHScript.prepare` 保持一致，读进来先剥。
      if (source.length > 0 && source.charCodeAt(0) == 0xFEFF) source = source.substr(1);

      final mod:String = modOfPath(path);
      var script:PsychLuaScript = new PsychLuaScript(path, source, mod);
      trace('[PsychLua] Loaded "$label" ($mod) api=${script.apiVersion}');
      // 报告里带上来源 mod：别的 mod 的脚本出现在这首歌的报告里（串 lua）一眼可见。
      reportLua('LOADED', label, mod == '' ? '（共享 mods 根目录）' : 'from mod: $mod');
      return script;
    }
    catch (e:Dynamic)
    {
      trace(' ERROR '.error() + '[PsychLua] Failed to load "$path": $e');
      reportLua('FAILED', label, Std.string(e));
      return null;
    }
    #else
    return null;
    #end
  }

  /**
   * Locate a script among the Psych mods, honouring the load order.
   *
   * The order is Psych's (`Paths.modFolders()`): the mod the song came from, then the mods whose
   * `pack.json` says `runsGlobally`, then the shared `mods/` folder. A mod may also place its
   * scripts under a `shared/` folder, which is where V-Slice keeps shared assets, so both layouts
   * are tried - see `PsychMods.findFile()`.
   */
  static function resolveScript(relative:String):Null<
    {path:String, mod:String}>
  {
    #if sys
    var path:Null<String> = PsychMods.findFile(relative, true);
    if (path == null) return null;

    return {path: path, mod: modOfPath(path)};
    #else
    return null;
    #end
  }

  /**
   * 运行时再加载一个 Psych 脚本（Psych 的 `addLuaScript`）。
   *
   * 与 `beginForSong()` 里批量加载不同，这里只加载「当前正在跑的这场」里临时追加的脚本
   * （典型是 `Intro.lua` 在 `onCreate` 里 `addLuaScript('data/.../events.lua')`）。
   * 走和批量加载一样的激活流程：setHost → 入 `_scripts` → 重建回调表 → 跑 `onCreate`。
   *
   * @return 新建的脚本，找不到或已存在时返回 null。
   */
  public static function addRuntimeScript(luaFile:String, ?ignoreAlreadyRunning:Bool = false):Null<PsychLuaScript>
  {
    #if sys
    if (ignoreAlreadyRunning != true)
    {
      for (s in _scripts)
      {
        if (s != null && !s.closed && s.fileName == luaFile) return s;
      }
    }

    var script:Null<PsychLuaScript> = loadScript(luaFile);
    if (script == null) return null;

    script.setHost(_host);
    _scripts.push(script);
    refreshCallbacks();

    if (CALLBACKS_ENABLED)
    {
      final ps:Null<PlayState> = _host?.playState();
      publishGlobals(ps, ps?.psychMustHitSection() ?? true, ps?.psychGfSection() ?? false);
      runScriptCallback(script, 'onCreate', []);
    }

    return script;
    #else
    return null;
    #end
  }

  /**
   * Psych's `removeLuaScript` / `removeHScript`: stop a runtime-added script and drop it from the
   * active set. Uses `stop()` (not `close()`) so a script that removes itself from inside its own
   * callback is not freed mid-call - the state is released at song end with every other script.
   * Returns true when a matching running script was found.
   */
  public static function removeRuntimeScript(luaFile:String):Bool
  {
    if (luaFile == null || luaFile.length == 0) return false;
    var removed:Bool = false;
    for (script in _scripts.copy())
    {
      if (script == null || script.closed) continue;
      if (script.fileName == luaFile || StringTools.endsWith(script.path, luaFile))
      {
        script.stop();
        _scripts.remove(script);
        removed = true;
      }
    }
    if (removed) refreshCallbacks();
    return removed;
  }

  /**
   * Work out which mod a resolved path belongs to.
   *
   * A file which sits directly in the mods folder (`mods/scripts/x.lua`) belongs to no mod, so it
   * reports the current mod instead, which is what Psych's `Mods.currentModDirectory` holds there.
   */
  static function modOfPath(path:String):String
  {
    var root:Null<String> = PsychMods.modsRoot();
    if (root == null || path == null || !path.startsWith(root)) return PsychMods.currentMod();

    var rest:String = path.substr(root.length);
    while (rest.length > 0 && (rest.charAt(0) == '/' || rest.charAt(0) == '\\'))
    {
      rest = rest.substr(1);
    }

    var slash:Int = rest.indexOf('/');
    if (slash < 0) slash = rest.indexOf('\\');
    if (slash <= 0) return PsychMods.currentMod();

    return rest.substring(0, slash);
  }

  /**
   * Every `.lua` file under a folder, as mod-relative paths, across the folders Psych would search.
   *
   * @param dirs When supplied, scan these root folders instead of the normal mod search order.
   */
  public static function listLuaFiles(folder:String, ?dirs:Null<Array<String>>):Array<String>
  {
    var result:Array<String> = [];

    for (name in PsychMods.listFiles(folder, '.lua', true, dirs))
    {
      result.push('$folder/$name');
    }

    return result;
  }

  /**
   * The chart folders a Psych song owns, derived from its display name.
   *
   * Psych names the folder with `Paths.formatToSongPath` (`Too Slow (Noimix)` →
   * `too-slow-(noimix)`), which keeps punctuation. The id V-Slice uses instead is a `slugify` of
   * the same name (`too-slow-noimix`), so try both spellings, plus the id itself, and finally ask
   * the filesystem for the real folder name — a song whose folder contains `_`, `(`, or a run of
   * spaces would otherwise silently load no `data/<song>/*.lua` at all.
   *
   * `public`：歌曲 Lua 编辑器（`SongLuaScope`）要按**同一套**规则找出"这首歌的脚本"，
   * 否则编辑器里看到的目录和运行时真正加载的目录会不一致 —— 那种错最难查（编辑器说没有，
   * 游戏里却在跑）。不要为了"封装"在别处复制这段逻辑。
   */
  public static function songFolders(songId:String):Array<String>
  {
    var result:Array<String> = [];

    #if sys
    var song:Null<funkin.modding.PsychModHandler.PsychSong> = PsychModHandler.psychSongs.get(songId);
    if (song != null)
    {
      for (candidate in [PsychModHandler.formatToSongPath(song.name), PsychModHandler.slugify(song.name)])
      {
        if (candidate != null && candidate.length > 0 && !result.contains(candidate)) result.push(candidate);
      }
    }

    if (!result.contains(songId)) result.push(songId);

    // Grow the list while iterating: a spelling found on disk is added so the caller reads the
    // real folder, and the spelling that missed is kept (harmless, it just lists nothing).
    var index:Int = 0;
    while (index < result.length)
    {
      var actual:Null<String> = PsychMods.findDirectoryName('data/${result[index]}');
      if (actual != null && !result.contains(actual)) result.push(actual);
      index++;
    }
    #end

    return result;
  }

  /**
   * Every callback name the engine dispatches to Psych scripts.
   *
   * Taken from the PlayState callback sites in `source-p`, so a script which implements any of
   * these is picked up.
   */
  public static final KNOWN_CALLBACKS:Array<String> = ['onCreate', 'onCreatePost', 'onDestroy', 'onUpdate', 'onUpdatePost', 'onPause', 'onResume', 'onSongStart', 'onStartCountdown', 'onCountdownStarted', 'onCountdownTick', 'onEndSong', 'onSongEnd', 'onGameOver', 'onGameOverStart', 'onGameOverConfirm', 'onStepHit', 'onBeatHit', 'onSectionHit', 'onNextDialogue', 'onSkipDialogue', 'onTweenCompleted', 'onTimerCompleted', 'onSoundFinished', 'onMoveCamera', 'onEvent', 'onStartSong', 'onRecalculateRating', 'preUpdateScore', 'onUpdateScore', 'onSpawnNote', 'onSpawnNotePost', 'goodNoteHit', 'goodNoteHitPre', 'opponentNoteHit', 'opponentNoteHitPre', 'noteMiss', 'noteMissPress', 'noteMissPre', 'onKeyPressPre', 'onKeyPress', 'onKeyReleasePre', 'onKeyRelease', 'onKeyPressed', 'onKeyReleased', 'onGhostTap', 'onPlayerHit', 'onPlayerMiss', 'onBotPlayMode', 'onDestroyPost', 'onCustomSubstateCreate', 'onCustomSubstateCreatePost', 'onCustomSubstateUpdate', 'onCustomSubstateUpdatePost', 'onCustomSubstateDestroy', 'onStateCreate', 'onStateCreatePost', 'onStateDestroy', 'onStateDestroyPost'];
}

/**
 * One line of the per-song Lua load report (`_loadReport`).
 */
typedef LuaReportEntry =
{
  var status:String; // 'LOADED' | 'MISSING' | 'FAILED' | 'RUNTIME'
  var path:String;
  var detail:String;
}

/**
 * One spawned note and the side it belongs to, in the combined Psych `notes` group order.
 */
private typedef PsychNoteEntry =
{
  var note:NoteSprite;
  var isPlayer:Bool;
}

private typedef PsychUnspawnNote =
{
  var data:SongNoteData;
  var isPlayer:Bool;
  var texture:Null<String>;
  var noAnimation:Bool;
  // Psych's `unspawnNotes` are real Note objects, so scripts can read AND write any field
  // (`scale.y`, `color`, `multAlpha`, ...). V-Slice spawns sprites lazily, so every scripted
  // field is parked here and replayed onto the NoteSprite when it spawns.
  var overrides:Map<String, Dynamic>;
}
