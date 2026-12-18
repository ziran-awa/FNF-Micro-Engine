package funkin.data.stage;

import funkin.play.stage.Stage;
import funkin.play.stage.ScriptedStage;
import funkin.modding.PsychModHandler;
import funkin.util.tools.ISingleton;
import funkin.data.DefaultRegistryImpl;

@:nullSafety
class StageRegistry extends BaseRegistry<Stage, StageData, StageEntryParams> implements ISingleton implements DefaultRegistryImpl
{
  /**
   * The current version string for the stage data format.
   * Handle breaking changes by incrementing this value
   * and adding migration to the `migrateStageData()` function.
   */
  public static final STAGE_DATA_VERSION:thx.semver.Version = "1.0.2";

  public static final STAGE_DATA_VERSION_RULE:thx.semver.VersionRule = ">=1.0.0 <1.1.0";

  public function new()
  {
    super('STAGE', 'stages', STAGE_DATA_VERSION_RULE);
  }

  /**
   * Fetch a stage, including the ones shipped by Psych and Codename Engine mods.
   *
   * Those stages are not files under `data/stages/`, so they are constructed on demand; `Stage`
   * knows how to read them, see its constructor.
   *
   * @param id The stage id.
   * @param params Optional registry parameters.
   * @return The stage, or `null` when no stage or mod stage has that id.
   */
  public override function fetchEntry(id:String, ?params:Null<StageEntryParams>):Null<Stage>
  {
    #if sys
    var psychKey:Null<String> = PsychModHandler.findPsychStageKey(id);
    // 只有 `stages/<id>.lua` 的脚本舞台也成立（Psych 用 `StageData.dummy()` 的站位兜底），
    // 不认它的话 `fetchEntry()` 返回 null，PlayState 弹「舞台加载失败」。
    if (psychKey == null) psychKey = PsychModHandler.findStageScriptKey(id);

    // 这里必须问 `super.hasEntry()`：本类把 `hasEntry()` 改成了「内置 或 模组舞台」，
    // 再用自己的 `hasEntry()` 判断会让分支永远进不来，模组舞台也就 `fetchEntry` 成 `null`。
    if (!super.hasEntry(id) && psychKey != null)
    {
      try
      {
        return new Stage(id);
      }
      catch (e:Dynamic)
      {
        trace(' WARNING '.warning() + 'Failed to read mod stage "${id}": $e');
        return null;
      }
    }
    #end

    return super.fetchEntry(id, params);
  }

  /**
   * 这个 id 是不是 Psych / Codename 模组里的舞台（`stages/<name>.json` 或 `stages/<name>.lua`）。
   *
   * 模组舞台不走 `data/stages/`，注册表里没有条目，所以要单独判一次；同名以内置为准。
   */
  public function isModStage(id:String):Bool
  {
    #if sys
    if (id == null || id.length == 0) return false;
    if (super.hasEntry(id)) return false;
    return PsychModHandler.findPsychStageKey(id) != null || PsychModHandler.findStageScriptKey(id) != null;
    #else
    return false;
    #end
  }

  /**
   * 内置舞台 + 模组舞台。
   *
   * 舞台编辑器的「预设」列表、任何列舞台 id 的地方都吃这个方法，所以在这里合并，
   * 模组舞台就能和内置舞台一样被挑到。
   */
  public override function hasEntry(id:String):Bool
  {
    return super.hasEntry(id) || isModStage(id);
  }

  /**
   * {@inheritDoc}
   *
   * 追加模组舞台时只保留**文件名**（Psych 用文件名寻址舞台），并且跳过和内置重名的：
   * `findPsychStageKey()` 的语义就是「内置优先」，列表也得遵守，否则同一个 id 出现两次。
   */
  public override function listEntryIds():Array<String>
  {
    var ids:Array<String> = super.listEntryIds();

    #if sys
    for (key in PsychModHandler.listPsychStageKeys())
    {
      var slash:Int = key.lastIndexOf('/');
      if (slash < 0) continue;

      var name:String = key.substr(slash + 1);
      if (name.length == 0) continue;

      // 不同模组可能有同名舞台文件。按 `findPsychStageKey()` 的顺序（先扫到的赢）
      // 只保留第一次出现的那个，避免列表里重复。
      var duplicate:Bool = false;
      for (existing in ids)
      {
        if (existing.toLowerCase() == name.toLowerCase())
        {
          duplicate = true;
          break;
        }
      }
      if (duplicate) continue;

      ids.push(name);
    }
    #end

    return ids;
  }

  /**
   * 模组舞台没有 V-Slice 的 `"version"` 字段，给一个当前版本让迁移逻辑放行。
   */
  public override function fetchEntryVersion(id:String):Null<thx.semver.Version>
  {
    if (isModStage(id)) return STAGE_DATA_VERSION;
    return super.fetchEntryVersion(id);
  }

  /**
   * 模组舞台直接读模组里的 JSON/XML，不走 V-Slice 的迁移链。
   */
  public override function parseEntryDataWithMigration(id:String, version:Null<thx.semver.Version>):Null<StageData>
  {
    if (isModStage(id))
    {
      #if sys
      var key:Null<String> = PsychModHandler.findPsychStageKey(id);
      if (key == null) return null;
      return PsychModHandler.readPsychStage(key);
      #else
      return null;
      #end
    }

    return super.parseEntryDataWithMigration(id, version);
  }
}

typedef StageEntryParams =
{
}
