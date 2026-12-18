package funkin.data.story.level;

import funkin.util.SortUtil;
import funkin.ui.story.Level;
import funkin.ui.story.ScriptedLevel;
import funkin.util.tools.ISingleton;
import funkin.data.DefaultRegistryImpl;
import funkin.modding.PsychModHandler;

@:nullSafety
class LevelRegistry extends BaseRegistry<Level, LevelData, LevelEntryParams> implements ISingleton implements DefaultRegistryImpl
{
  /**
   * The current version string for the level data format.
   * Handle breaking changes by incrementing this value
   * and adding migration to the `migrateLevelData()` function.
   */
  public static final LEVEL_DATA_VERSION:thx.semver.Version = "1.0.2";

  public static final LEVEL_DATA_VERSION_RULE:thx.semver.VersionRule = ">=1.0.0 <1.1.0";

  public function new()
  {
    super('LEVEL', 'levels', LEVEL_DATA_VERSION_RULE);
  }

  /**
   * A list of all the story weeks from the base game, in order.
   * @return Array<String>
   */
  public function listBaseGameEntryIds():Array<String>
  {
    // This MUST be hard-coded (overriding the auto-generated method)
    // because the auto-generated method spits out values in alphabetical order.
    return ['tutorial', 'week1', 'week2', 'week3', 'week4', 'week5', 'week6', 'week7', 'weekend1', 'sserafim'];
  }

  /**
   * A list of all the story weeks in the game, in order.
   * Modded levels are in alphabetical order at the end of the list.
   * @return Array<String>
   */
  public function listSortedLevelIds():Array<String>
  {
    var result:Array<String> = listEntryIds();
    result.sort(SortUtil.defaultsThenAlphabetically.bind(listBaseGameEntryIds()));
    return result;
  }

  /**
   * A list of every level, including the weeks declared by Psych Engine mods.
   *
   * Psych weeks are not files under `data/levels/`, so the base registry cannot discover them;
   * they are appended here from `PsychModHandler` and read by `Level._fetchData()`.
   *
   * @return Array<String>
   */
  public function listAllLevelIds():Array<String>
  {
    var result:Array<String> = listSortedLevelIds();

    #if sys
    for (week in PsychModHandler.weeks)
    {
      if (!result.contains(week.id)) result.push(week.id);
    }
    #end

    return result;
  }

  /**
   * Whether the given id belongs to a week declared by a Psych Engine mod.
   *
   * @param id The level id to test.
   * @return `true` for a Psych week.
   */
  public function isPsychWeek(id:String):Bool
  {
    #if sys
    return PsychModHandler.isPsychWeekId(id);
    #else
    return false;
    #end
  }

  /**
   * Fetch a level by id, including the weeks declared by Psych Engine mods.
   *
   * Psych weeks are not present in the `entries` map (they are not files under `data/levels/`),
   * so they are constructed on demand. `Level` knows how to read them, see its `_fetchData()`.
   *
   * @param id The level id.
   * @param params Optional registry parameters.
   * @return The level, or `null` when no level or Psych week has that id.
   */
  public override function fetchEntry(id:String, ?params:Null<LevelEntryParams>):Null<Level>
  {
    #if sys
    // Make sure the lazily-built week list exists before deciding that an id is unknown.
    //
    // Read the property, do NOT call `PsychModHandler.scan()`: `scan()` re-reads every mod folder
    // unconditionally, and this method runs once per level lookup (the story menu asks for every
    // level). That turned "open the story menu" into a full rescan of `mods/` per level.
    // `weeks` scans on first access and then serves the cached array.
    final psychWeeks = PsychModHandler.weeks;

    if (psychWeeks.length > 0 && !hasEntry(id) && PsychModHandler.isPsychWeekId(id))
    {
      try
      {
        return new Level(id);
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + 'Failed to read Psych week "${id}": $e');
        return null;
      }
    }
    #end

    return super.fetchEntry(id, params);
  }
}

typedef LevelEntryParams =
{
}
