package funkin.modding.psych;

import llua.Lua;
import llua.State;
import llua.Convert;

/**
 * Routes Lua callbacks to the script that is currently running.
 *
 * `llua` keeps one global callback registry keyed by function name (`Lua_helper.callbacks`), so
 * two Psych scripts that both define `onUpdatePost` would fight over the same entry. Psych solves
 * this by giving every script its own callback map and resolving the call against whichever
 * script is executing.
 *
 * This class does the same: {@link rebuild} registers every callback name any loaded script
 * defines, and {@link dispatch} looks the call up in the running script's own map.
 */
@:nullSafety
class PsychLuaRegistry
{
  /**
   * Every script the game currently has loaded.
   */
  public static var scripts(default, null):Array<PsychLuaScript> = [];

  static var registered:Array<String> = [];

  /**
   * Replace the loaded script list and re-register the callbacks they define.
   *
   * @param list The new list of scripts.
   */
  public static function setScripts(list:Array<PsychLuaScript>):Void
  {
    scripts = list;

    var names:Array<String> = [];
    for (script in scripts)
    {
      if (script == null || script.closed) continue;
      for (name in script.callbacks.keys())
      {
        if (!names.contains(name)) names.push(name);
      }
    }

    // New names become visible to Lua; names no script defines any more are dropped so the
    // dispatch never fires for a callback nobody implements.
    for (name in names)
    {
      if (!registered.contains(name)) registered.push(name);
    }

    for (name in registered.copy())
    {
      if (names.contains(name)) continue;
      registered.remove(name);
    }
  }

  /**
   * Whether any loaded script defines the given callback.
   */
  public static function anyHas(callback:String):Bool
  {
    for (script in scripts)
    {
      if (script != null && !script.closed && script.has(callback)) return true;
    }
    return false;
  }

  /**
   * Call a callback on every script which defines it.
   *
   * @param callback The callback name.
   * @param args The arguments to pass.
   */
  public static function callAll(callback:String, args:Array<Dynamic>):Void
  {
    for (script in scripts)
    {
      if (script == null || script.closed || !script.has(callback)) continue;
      script.call(callback, args);
    }
  }

  /**
   * Call a callback on one script.
   */
  public static function callOn(script:PsychLuaScript, callback:String, args:Array<Dynamic>):Dynamic
  {
    if (script == null || script.closed) return null;
    return script.call(callback, args);
  }

  /**
   * The scripts currently executing a callback, innermost last.
   *
   * A call can nest: `triggerEvent()` runs inside one script's Lua call and immediately dispatches
   * `onEvent` on every other script, so this has to be a stack rather than a single slot, or the
   * outer call would lose track of itself.
   */
  static final stack:Array<PsychLuaScript> = [];

  /**
   * The script which is currently executing a callback, if any.
   *
   * `llua` reports only the function name, so the running script is tracked here while a call
   * is in flight.
   */
  public static var current(get, never):Null<PsychLuaScript>;

  static function get_current():Null<PsychLuaScript>
  {
    return stack.length == 0 ? null : stack[stack.length - 1];
  }

  /**
   * Mark a script as the one executing, so {@link dispatch} resolves against its callbacks.
   */
  public static function enter(script:PsychLuaScript):Void
  {
    stack.push(script);
  }

  /**
   * Clear the executing script marker, restoring whichever script was running before it.
   */
  public static function leave():Void
  {
    if (stack.length > 0) stack.pop();
  }

  /**
   * Called by `llua` when Lua invokes one of the registered names.
   *
   * @param callback The function name Lua called.
   * @return The number of values pushed as the result.
   */
  public static function dispatch(callback:String):Int
  {
    var script:Null<PsychLuaScript> = current;
    if (script == null || script.closed || !script.has(callback)) return 0;

    var result:Dynamic = script.call(callback, []);
    if (result == null) return 0;

    // `toLua` refuses a value it has no representation for (a class instance, a function...) and
    // pushes NOTHING in that case. Returning 1 anyway would tell Lua a result is on the stack when
    // there is none - a stack imbalance that corrupts every subsequent push on this state, among
    // them `publishGlobals`' `lua_setglobal` calls.
    if (!PsychLuaScript.pushValue(script.state, result, 'callback return ' + callback))
    {
      // `pushValue` left a `nil` placeholder behind, but nothing is claimed on the stack below.
      llua.Lua.pop(script.state, 1);
      return 0;
    }
    return 1;
  }
}
