package funkin.modding.psych;

import haxe.io.Path;
import llua.Convert;
import llua.Lua;
import llua.LuaL;
import llua.State;

/**
 * One Lua script belonging to a Psych Engine mod.
 *
 * Psych scripts are plain Lua files: the engine runs them once, then calls the global functions
 * they define (`onCreate`, `onUpdatePost`, `onStepHit`, `goodNoteHit`, ...). A script may also
 * declare `function getVersion() return '0.6.3' end` to say which Psych API it targets.
 *
 * `llua` keeps a single global callback registry keyed by function name, while Psych gives every
 * script its own set of callbacks. `PsychLuaScript` therefore registers its exposed functions
 * through {@link PsychLuaRegistry}, which resolves the call to the script that is currently
 * running rather than to whichever script registered the name last.
 */
@:nullSafety
// `initializeNativeCallbackBridge()` has to reach `Lua.set_callbacks_function`, which linc_luajit
// declares private. See that function for why it is needed at all.
@:access(llua.Lua)
class PsychLuaScript
{
  /**
   * The absolute path this script was loaded from.
   */
  public final path:String;

  /**
   * The file name, used in log messages.
   */
  public final fileName:String;

  /**
   * The Lua state backing this script.
   */
  public final state:State;

  /**
   * Every callback this script defines, keyed by its Lua function name.
   *
   * The value is a reference to the Lua function itself, kept in the state's registry so it
   * survives between calls.
   */
  public final callbacks:Map<String, Int> = new Map<String, Int>();

  /**
   * The mod the script came from, or an empty string for the base game.
   */
  public final modFolder:Null<String>;

  /**
   * Whether the script must not be called again.
   *
   * Set either because the script asked to stop (Psych's Lua `close()`) or because {@link close}
   * released its state. Both mean the same thing to everything that dispatches callbacks.
   */
  public var closed(default, null):Bool = false;

  /**
   * Whether the Lua state has been released.
   *
   * Kept apart from `closed` because Psych's `close()` only stops the callbacks and leaves the state
   * alive, so a script which called it still has to be shut down properly later - and `close()`
   * would skip that if it tested `closed`, leaking the state.
   */
  var released:Bool = false;

  /**
   * Whether the script is currently executing, which is how `PsychLuaRegistry` routes callbacks.
   */
  public var running(default, null):Bool = false;

  /**
   * The Psych API version the script declares, or an empty string.
   */
  public var apiVersion(default, null):String = '';

  /**
   * The Psych API functions this script can call.
   */
  public final api:PsychLuaApi;

  /**
   * Whether the script failed and should be reported once rather than on every callback.
   */
  public var errored(default, null):Bool = false;

  public function new(path:String, source:String, ?modFolder:String)
  {
    this.path = path;
    this.fileName = Path.withoutDirectory(path);
    this.modFolder = modFolder;

    state = LuaL.newstate();
    if (state == null) throw 'Could not create a Lua state for "$path".';

    // Must run before the script does: this is the wiring that lets an API call from Lua reach the
    // Haxe function registered for it.
    initializeNativeCallbackBridge();

    LuaL.openlibs(state);

    // Sink for `Lua_helper.trace`, which is what the library's `print` replacement calls.
    //
    // Logging goes straight to stdout rather than through `trace`: this runs from inside a Lua C
    // call, and re-entering Haxe's trace system from there is not safe.
    var logName2:String = this.fileName;
    llua.Lua.Lua_helper.trace = function(message:String, ?info:haxe.PosInfos):Void
    {
      var line:String = '[lua:$logName2] $message';
      Sys.stdout().writeString('$line\n');
      PsychLuaManager.fileLog(line);
    };

    // Needs the sink above to already exist, and `_G` to already exist from `openlibs`.
    initializeNativeTraceBridge(state);

    // The API must exist before the script runs, because a Psych script may call functions at the
    // top level (several do, to set up tables of positions).
    api = new PsychLuaApi(this);
    api.install(null);

    // Psych hands scripts sentinel globals they `return` from a callback to tell the engine to stop
    // its own handling (`return Function_Stop` in `goodNoteHitPre` cancels the hit, for example).
    // Without these globals a script that returns one gets `nil` back and can never cancel anything.
    // Done after every `final` field above is set so the constructor is allowed to call a method.
    installSentinelGlobals();

    // Psych snapshots `PlayState.seenCutscene` into each script's globals once when the script is
    // built (FunkinLua `initVars`) and never pushes later changes. An `onStartCountdown` script
    // therefore still reads `false` on the first countdown even though Haxe flips its own copy to
    // `true` just before dispatching the hook - the intro video depends on that. It must be set
    // before the script body runs, like every other global above.
    setGlobal('seenCutscene', PsychLuaManager.seenCutscene);

    // Point `llua`'s global callback table at *this* script's closures while the script runs, so
    // any API call it makes (here at the top level, or later from a callback) resolves to this
    // script's own functions rather than to whichever script was registered last. `current` lets
    // the rest of the engine know which script is executing.
    var previousCallbacks:haxe.ds.StringMap<Dynamic> = llua.Lua.Lua_helper.callbacks;
    llua.Lua.Lua_helper.callbacks = api.closures;
    PsychLuaRegistry.enter(this);
    try
    {
      // `luaL_loadbuffer` takes a *byte* count, not a character count. Handing it `source.length`
      // truncates every script that contains a non-ASCII character, cutting the tail off the file
      // and turning it into a syntax error: the script then fails to load at all, which reads as
      // "some scripts just never run".
      var byteLength:Int = haxe.io.Bytes.ofString(source).length;
      var status:Int = LuaL.loadbuffer(state, source, byteLength, '@$fileName');
      if (status != Lua.LUA_OK)
      {
        var message:String = Lua.tostring(state, -1);
        Lua.pop(state, 1);
        throw 'Lua syntax error in "$fileName": $message';
      }

      status = Lua.pcall(state, 0, Lua.LUA_MULTRET, 0);
      if (status != Lua.LUA_OK)
      {
        var message:String = Lua.tostring(state, -1);
        Lua.pop(state, 1);
        throw 'Lua error while running "$fileName": $message';
      }
    }
    catch (e:Dynamic)
    {
      // Haxe has no `finally`; run the cleanup on the error path too, then re-throw so the
      // script still fails to load.
      PsychLuaRegistry.leave();
      llua.Lua.Lua_helper.callbacks = previousCallbacks;
      throw e;
    }
    PsychLuaRegistry.leave();
    llua.Lua.Lua_helper.callbacks = previousCallbacks;

    readApiVersion();
  }

  /**
   * Read the `getVersion` global, which Psych scripts use to declare their target API version.
   */
  function readApiVersion():Void
  {
    Lua.getglobal(state, 'getVersion');
    if (Lua.isfunction(state, -1) == 0)
    {
      Lua.pop(state, 1);
      return;
    }

    if (Lua.pcall(state, 0, 1, 0) == Lua.LUA_OK)
    {
      if (Lua.isstring(state, -1)) apiVersion = Lua.tostring(state, -1);
      Lua.pop(state, 1);
    }
    else
    {
      Lua.pop(state, 1);
    }
  }

  /**
   * Publish a value as a global in this script's state.
   *
   * Psych exposes the song's state as plain Lua globals - `curBeat`, `curStep`, `mustHitSection`,
   * `health`, `screenWidth` and so on - and re-publishes them every frame. Scripts read them as
   * ordinary variables, so a global the engine never sets is `nil`, and the first comparison or
   * arithmetic on it aborts the callback that touched it. That failure is silent from the script's
   * point of view and very confusing from the outside: the script "runs" but stops halfway.
   *
   * @param name The global's name.
   * @param value The value, converted with `Convert.toLua` so numbers, strings, booleans and
   *              arrays all land in Lua with the right type.
   */
  public function setGlobal(name:String, value:Dynamic):Void
  {
    if (closed) return;

    // `toLua` refuses a value it has no representation for, and pushes nothing when it does, so
    // the stack must not be touched in that case or `setglobal` would consume the wrong slot.
    if (!pushValue(state, value, 'global ' + name))
    {
      // `pushValue` left a `nil` placeholder behind; the caller is not going to `setglobal` it.
      Lua.pop(state, 1);
      return;
    }

    Lua.setglobal(state, name);
  }

  /**
   * Which `(callback, value type)` pairs failed to convert into a Lua value.
   *
   * `llua.Convert` reports a rejection with a bare `haxe value not supported` trace that carries no
   * name at all, so a script half-broken by one unsupported return value was untraceable. Keyed by
   * `callback:type` so a per-frame callback cannot flood the log.
   */
  static final unsupportedValueReported:Map<String, Bool> = [];

  /**
   * Describe a value the way a Lua author thinks of it, for diagnostics only.
   */
  static function describeLuaValue(value:Dynamic):String
  {
    if (value == null) return 'null';

    return switch (Type.typeof(value))
    {
      case TClass(c): Type.getClassName(c) + (Std.isOfType(value, String) ? '("' + value + '")' : '');
      case TEnum(e): 'enum ' + Type.getEnumName(e) + '.' + Std.string(value);
      case TFunction: 'function';
      case TObject: 'anonymous {' + Reflect.fields(value).join(',') + '}';
      case _: Std.string(value);
    };
  }

  /**
   * Push a value onto the Lua stack, reporting (once per callback/type) when Lua cannot hold it.
   *
   * A rejected value must still leave exactly one slot on the stack: callers pass a fixed argument
   * count to `pcall`, so silently pushing nothing would make Lua read whatever happened to be
   * underneath - a stack imbalance that shows up as unrelated `attempt to index a nil value` errors
   * in a completely different part of the script.
   *
   * @param state The script's state.
   * @param value The value to push.
   * @param context Who is pushing it, e.g. `arg of onUpdate` or `return of getProperty`.
   * @return Whether the real value (and not `nil`) was pushed.
   */
  public static function pushValue(state:llua.State, value:Dynamic, context:String):Bool
  {
    // Nested values are the quiet half of this problem: `Convert.objectToLua` recurses into
    // anonymous objects and arrays, so a single unsupported *field* aborts the table half-way and
    // prints the same nameless trace. Sanitising first keeps every container well-formed.
    switch (Type.typeof(value))
    {
      case TObject:
        value = sanitizeForLua(value, context, 0);
      case TClass(c):
        if (c != String) value = sanitizeForLua(value, context, 0);
      default:
    }

    if (llua.Convert.toLua(state, value)) return true;

    // Defensive only: `sanitizeForLua` already guarantees something `Convert` accepts.
    reportUnsupportedValue(value, context);
    Lua.pushnil(state);
    return false;
  }

  /**
   * Report a value Lua cannot hold, once per `(context, type)` pair, and return `null`.
   */
  static function reportUnsupportedValue(value:Dynamic, context:String):Dynamic
  {
    var description:String = describeLuaValue(value);
    var key:String = context + '=' + description;
    if (!unsupportedValueReported.exists(key))
    {
      unsupportedValueReported.set(key, true);
      trace('[lua] cannot hand $description to Lua from $context (pushed nil instead)');
    }
    return null;
  }

  /**
   * Copy a value into something `llua.Convert.toLua` can definitely push, replacing the leaves it
   * cannot represent with `nil` (each one reported).
   *
   * Only containers and class instances reach this; numbers, booleans and strings are returned
   * as-is by the caller's fast path, so the per-frame `publishGlobals` cost is unchanged.
   */
  static function sanitizeForLua(value:Dynamic, context:String, depth:Int):Dynamic
  {
    if (value == null) return null;

    switch (Type.typeof(value))
    {
      case TNull, TBool, TInt, TFloat:
        return value;
      case TClass(c):
        if (c == String) return value;

        if (c == Array)
        {
          var source:Array<Dynamic> = cast value;
          var copy:Array<Dynamic> = [];
          for (item in source) copy.push(sanitizeForLua(item, context, depth + 1));
          return copy;
        }

        // `haxe.ds.StringMap` is the one map `Convert` knows how to push.
        if (Std.isOfType(value, haxe.ds.StringMap))
        {
          var source:haxe.ds.StringMap<Dynamic> = cast value;
          var copy:haxe.ds.StringMap<Dynamic> = new haxe.ds.StringMap<Dynamic>();
          for (key => item in source) copy.set(key, sanitizeForLua(item, context, depth + 1));
          return copy;
        }

        // A real instance (a sprite, a camera...) has no Lua representation at all.
        return reportUnsupportedValue(value, context);
      case TObject:
        // Guards against a self-referencing structure handed in by a script.
        if (depth > 6) return reportUnsupportedValue(value, context);

        var copy:Dynamic = {};
        for (field in Reflect.fields(value)) Reflect.setField(copy, field, sanitizeForLua(Reflect.field(value, field), context, depth + 1));
        return copy;
      default:
        return reportUnsupportedValue(value, context);
    }
  }

  /**
   * The sentinel strings Psych's own callbacks return.
   *
   * Kept identical to `source-p/psychlua/LuaUtils.hx` so a value a script hands back compares equal
   * to the one Psych would have produced.
   */
  public static final FUNCTION_STOP:String = '##PSYCHLUA_FUNCTIONSTOP';

  public static final FUNCTION_CONTINUE:String = '##PSYCHLUA_FUNCTIONCONTINUE';
  public static final FUNCTION_STOP_LUA:String = '##PSYCHLUA_FUNCTIONSTOPLUA';
  public static final FUNCTION_STOP_HSCRIPT:String = '##PSYCHLUA_FUNCTIONSTOPHSCRIPT';
  public static final FUNCTION_STOP_ALL:String = '##PSYCHLUA_FUNCTIONSTOPALL';

  /**
   * Publish Psych's `Function_*` sentinels as globals, the way `FunkinLua`'s constructor does.
   */
  function installSentinelGlobals():Void
  {
    setGlobal('Function_Stop', FUNCTION_STOP);
    setGlobal('Function_Continue', FUNCTION_CONTINUE);
    setGlobal('Function_StopLua', FUNCTION_STOP_LUA);
    setGlobal('Function_StopHScript', FUNCTION_STOP_HSCRIPT);
    setGlobal('Function_StopAll', FUNCTION_STOP_ALL);
  }

  /**
   * Whether a value returned from a callback asks the engine to stop its built-in handling.
   */
  public static function isStopSentinel(value:Dynamic):Bool
  {
    return value == FUNCTION_STOP || value == FUNCTION_STOP_LUA || value == FUNCTION_STOP_ALL;
  }

  #if cpp
  /**
   * Holds the closure handed to {@link initializeNativeCallbackBridge} so the GC keeps it alive.
   */
  static var nativeCallbackBridge:Null<Dynamic> = null;
  #end

  /**
   * Wire linc_luajit's native callback trampoline up to {@link psychCallbackHandler}.
   *
   * Every function the Psych API exposes (`makeLuaSprite`, `setProperty`, `debugPrint`, ...) is a
   * native C closure installed by `Lua.add_callback_function()`. That closure's whole body is:
   *
   *     static int luaCallback(lua_State *L) {
   *       return event_fn(L, ::String(lua_tostring(L, lua_upvalueindex(1))));
   *     }
   *
   * and `event_fn` is a plain `static` C++ function pointer which starts out **null**. The only
   * code in the library that ever assigns it is `llua.Lua.init_callbacks()`, which is private and
   * which nothing in this engine (or in the library itself) calls.
   *
   * So as shipped, the first API call a script makes jumps through a null pointer. That is a
   * segfault *below* the Haxe runtime: no exception ever reaches `CrashHandler`, so the game dies
   * with no log entry and no error dialog, and the window simply disappears. It is what made
   * callback dispatch look like a freeze, and it happens on the very first `onCreate` that touches
   * the API.
   *
   * Calling this once per Lua state is enough and cheap: `event_fn` is process-global, and the
   * assignment is idempotent.
   */
  static function initializeNativeCallbackBridge():Void
  {
    #if cpp
    var bridge = cpp.Callable.fromStaticFunction(psychCallbackHandler);

    // The C++ side only keeps the raw function pointer, so the Haxe closure behind it has to stay
    // reachable; otherwise the GC frees it and `event_fn` dangles a second time.
    nativeCallbackBridge = bridge;

    // What the private, never-called `Lua.init_callbacks()` does, except that the trampoline is
    // ours. See `psychCallbackHandler`.
    Lua.set_callbacks_function(bridge);
    #end
  }

  #if cpp
  /**
   * The trampoline the native side calls for every Lua-to-Haxe API call.
   *
   * This is `Lua_helper.callback_handler` with one repair: that version only pushes a result when
   * the value is non-null, yet always reports having produced one. Lua then reads whatever is left
   * on the stack - the call's own last argument - so a function which legitimately returns nothing
   * hands the script a stray string. That is what turns `getProperty('some.missing.path')` into a
   * string and makes the next arithmetic on it fail, aborting the rest of the callback.
   *
   * @param state The Lua state making the call.
   * @param name The API function being called.
   * @return The number of values pushed onto the stack, which is always one.
   */
  // `Convert.fromLua` is declared to return `Any`, which the null checker rejects on assignment
  // even though a Lua value is always something; the callee is the one place this file needs it off.

  @:nullSafety(Off)
  static function psychCallbackHandler(state:State, name:String):Int
  {
    var callback:Null<Dynamic> = llua.Lua.Lua_helper.callbacks.get(name);
    if (callback == null) return 0;

    var args:Array<Dynamic> = [];
    for (i in 0...Lua.gettop(state))
    {
      var argumentIndex:Int = i + 1;
      if (Lua.type(state, argumentIndex) == Lua.LUA_TTABLE)
      {
        // llua.Convert.fromLuaTable reads the table at -2, so place this argument at the top.
        Lua.pushvalue(state, argumentIndex);
        args[i] = llua.Convert.fromLua(state, -1);
        Lua.pop(state, 1);
      }
      else
      {
        args[i] = llua.Convert.fromLua(state, argumentIndex);
      }
    }

    var result:Dynamic = Reflect.callMethod(null, callback, args);

    // `Convert.toLua` pushes `nil` for a null value, so void functions report nothing rather than
    // leaking an argument back to the script. When it refuses a value outright it pushes nothing,
    // and the promise below still has to be kept, so `nil` goes on by hand.
    pushValue(state, result, 'return of ' + name);

    return 1;
  }
  #end

  #if cpp
  /**
   * Holds the closure handed to {@link initializeNativeTraceBridge} so the GC keeps it alive.
   */
  static var nativeTraceBridge:Null<Dynamic> = null;
  #end

  /**
   * Forward Lua's `print` into `Lua_helper.trace`.
   *
   * `linc::helpers::hx_trace` invokes a C++ function pointer, so this has to be a plain static
   * function with no captures. The per-script `[lua:script.lua]` prefix comes from the dynamic
   * `Lua_helper.trace` sink the constructor installs.
   */
  static function forwardLuaTrace(message:String):Int
  {
    llua.Lua.Lua_helper.trace(message);
    return 0;
  }

  /**
   * Route Lua's `print` through Haxe (once per process) and install it into the given state.
   *
   * `llua` replaces `print` with a C function forwarding to a **static C++ function pointer** that
   * starts out null -- the same trap as the API callback trampoline, and the same symptom (a
   * segfault the first time a script prints). `Lua_helper.register_hxtrace()` would install it, but
   * it drops the `cpp.Callable` it creates, so the pointer can dangle; hence the explicit callable
   * kept in {@link nativeTraceBridge}.
   *
   * @param state The state whose `print` should be replaced.
   */
  static function initializeNativeTraceBridge(state:State):Void
  {
    #if cpp
    if (nativeTraceBridge == null)
    {
      nativeTraceBridge = cpp.Callable.fromStaticFunction(forwardLuaTrace);
      Lua.register_hxtrace_func(nativeTraceBridge);
    }

    // Repeatable per state: it just re-points `_G.print` at the native hook.
    Lua.register_hxtrace_lib(state);
    #end
  }

  /**
   * Prefix under which this script's callbacks are kept as Lua globals.
   *
   * Keeping them as individual globals (rather than registry references or a table) keeps the Lua
   * stack untouched during collection, which matters because an unbalanced stack makes the later
   * `pcall` fail to find its function and hang.
   */
  static final CALLBACK_PREFIX:String = '__psychCb_';

  /**
   * Look up every function this script defines that the engine knows how to call.
   *
   * @param knownCallbacks The callback names the engine dispatches.
   * @return The number of callbacks that were found.
   */
  public function collectCallbacks(knownCallbacks:Array<String>):Int
  {
    callbacks.clear();

    for (name in knownCallbacks)
    {
      // `getglobal` pushes the value, so every branch below has to pop exactly once.
      Lua.getglobal(state, name);
      var isFunction:Bool = Lua.isfunction(state, -1) != 0;

      if (isFunction)
      {
        // Re-push under the private name, then drop the original.
        Lua.pushvalue(state, -1);
        Lua.setglobal(state, CALLBACK_PREFIX + name);
        callbacks.set(name, 0);
      }

      Lua.pop(state, 1);
    }

    return callbacks.size();
  }

  /**
   * Whether this script defines the given callback.
   */
  public function has(callback:String):Bool
  {
    return callbacks.exists(callback);
  }

  /**
   * Call one of this script's callbacks.
   *
   * Every entry point into a script has to activate that script's context first: `llua` resolves
   * all Lua->Haxe API calls through ONE global table (`Lua_helper.callbacks`), so while a callback
   * runs the table must point at this script's closures. Dispatches made from synchronous hooks
   * (`onUpdate` etc.) already do that in `PsychLuaManager.call`; asynchronous entry points such as
   * a tween's `onComplete` or a `FlxTimer` tick called `script.call` directly and the Lua inside
   * them was then hitting an empty table - `setProperty`/`doTweenX`/`startVideo` silently became
   * no-ops and `getProperty(...) + x` died with "arithmetic on nil". Activating the context here
   * covers every entry point at once. Nested entries are safe: the table and the registry stack
   * are saved and restored per call.
   *
   * @param callback The callback name.
   * @param args The arguments to pass, converted to Lua values.
   * @return The callback's first return value, or `null` when it returned nothing.
   */
  public function call(callback:String, args:Array<Dynamic>):Dynamic
  {
    if (closed || errored || !callbacks.exists(callback)) return null;

    var previousCallbacks:Map<String, Dynamic> = llua.Lua.Lua_helper.callbacks;
    llua.Lua.Lua_helper.callbacks = api.closures;
    PsychLuaRegistry.enter(this);

    var result:Dynamic = null;
    try
    {
      result = callInternal(callback, args);
    }
    catch (e:Dynamic)
    {
      PsychLuaRegistry.leave();
      llua.Lua.Lua_helper.callbacks = previousCallbacks;
      throw e;
    }

    PsychLuaRegistry.leave();
    llua.Lua.Lua_helper.callbacks = previousCallbacks;
    return result;
  }

  function callInternal(callback:String, args:Array<Dynamic>):Dynamic
  {
    if (closed || errored || !callbacks.exists(callback)) return null;

    // Stack: [fn]
    Lua.getglobal(state, CALLBACK_PREFIX + callback);

    if (Lua.isfunction(state, -1) == 0)
    {
      Lua.pop(state, 1);
      return null;
    }

    for (arg in args)
    {
      // Always leaves exactly one slot: `pcall` is told `args.length` and an un-pushed argument
      // would shift every following one (and the function itself) out of place.
      pushValue(state, arg, 'arg of ' + callback);
    }

    running = true;
    var status:Int = Lua.pcall(state, args.length, 1, 0);
    running = false;

    if (status != Lua.LUA_OK)
    {
      var message:String = Lua.tostring(state, -1);
      Lua.pop(state, 1);
      // Written straight to stdout: this runs right after a Lua call, and re-entering Haxe's trace
      // system from there deadlocks. The log file gets the same line (rate-limited) through
      // `reportRuntimeError`, because a callback error that only showed on stdout was invisible in
      // the windowed exe - and this used to also disable the script for the rest of the song, so
      // one early nil read read as "the script loaded but nothing it made ever appeared". Psych
      // keeps calling a broken script and merely traces the error; the engine now matches that.
      Sys.stdout().writeString('[lua:$fileName] error in $callback(): $message\n');
      PsychLuaManager.reportRuntimeError(fileName, callback, message);
      return null;
    }

    var result:Dynamic = null;
    if (Lua.isnil(state, -1) == 0)
    {
      switch (Lua.type(state, -1))
      {
        case Lua.LUA_TBOOLEAN:
          result = Lua.toboolean(state, -1);
        case Lua.LUA_TNUMBER:
          result = Lua.tonumber(state, -1);
        case Lua.LUA_TSTRING:
          result = Lua.tostring(state, -1);
        default:
          result = null;
      }
    }
    Lua.pop(state, 1);
    return result;
  }

  /**
   * Mark the script as failed so it is skipped from now on.
   */
  public function markErrored():Void
  {
    errored = true;
  }

  /**
   * Shorthand for the objects this script created, kept for readability at the call sites.
   */
  public var objects(get, never):PsychLuaObjects;

  inline function get_objects():PsychLuaObjects
  {
    return api.objects;
  }

  /**
   * Give every loaded script the gameplay host, so its API functions can reach the game.
   *
   * @param host The host, or `null` outside a song.
   */
  public function setHost(host:Null<PsychLuaHost>):Void
  {
    api.host = host;
  }

  /**
   * Stop calling this script, which is what Psych's Lua `close()` does.
   *
   * Psych only stops the callbacks here and leaves the state alive - the script still holds its
   * objects and can be shut down normally later - so nothing is freed. Mods use it for one-shot
   * scripts (`inn.lua` closes itself once its intro fade finishes) so that their callbacks do not
   * keep firing for the rest of the song.
   *
   * Psych tears the state down right after the call which closed it, but that has to happen outside
   * the Lua call - freeing a state from inside its own callback is a use-after-free. Everything here
   * already skips `closed` scripts and `close()` releases the state at the end of the song, so the
   * only thing an immediate teardown would buy is a little memory, and it is not worth that risk.
   */
  public function stop():Void
  {
    closed = true;
  }

  /**
   * Release the Lua state. The script must not be used afterwards.
   */
  public function close():Void
  {
    if (released) return;
    released = true;
    closed = true;
    callbacks.clear();
    objects.clear();
    // `lua_close` frees the state, so nothing may touch `state` afterwards.
    Lua.close(state);
  }

  public function toString():String
  {
    return 'PsychLuaScript($fileName${modFolder == null ? '' : ' from $modFolder'})';
  }
}
