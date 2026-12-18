package funkin.modding;

import funkin.modding.psych.PsychLuaManager;
import funkin.modding.psych.PsychMods;

/**
 * Temporary probe which shows which global Lua scripts end up loaded for a song.
 *
 * This class exists only while Psych Engine global script scoping is being verified.
 */
class PsychGlobalScopeProbe
{
  public static function run():Void
  {
    #if sys
    trace('[Scope] enabled mods: ${PsychMods.enabledDirs().join(", ")}');
    trace('[Scope] runsGlobally mods: ${PsychMods.globalDirs().join(", ")}');
    trace('[Scope] currentMod before any song: "${PsychMods.currentMod()}"');

    // The decisive one: which folders does the global-script scan actually visit?
    var dirs:Array<String> = PsychMods.globalScriptDirs();
    trace('[Scope] globalScriptDirs (${dirs.length}): ${dirs.join(" | ")}');

    // And what does the scan find in them?
    var files:Array<String> = PsychLuaManager.listLuaFiles('scripts', dirs);
    trace('[Scope] global script files (${files.length}): ${files.join(", ")}');

    // What boot-time loading picked up.
    PsychLuaManager.loadGlobals();
    trace('[Scope] after loadGlobals: ${PsychLuaManager.scripts.length} script(s): '
      + [for (s in PsychLuaManager.scripts) s.fileName].join(", "));

    // Now simulate entering a song from the "hungry" mod and see what the set becomes.
    for (songId in ['unknown-hungry', 'eight-feet-tall', 'akage'])
    {
      var mod:String = PsychMods.applyCurrentModForSong(songId);
      trace('[Scope] song "$songId" -> currentMod="$mod", globalScriptDirs=${PsychMods.globalScriptDirs().length} dir(s)');
    }
    #end
  }
}
