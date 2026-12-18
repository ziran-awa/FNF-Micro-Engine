package funkin.ui.freeplay.components;

import flixel.FlxSprite;
import funkin.modding.PsychModHandler;

/**
 * The sprite for the difficulty
 */
@:nullSafety
class DifficultySprite extends FlxSprite
{
  public var difficultyId:String;

  public function new(diffId:String)
  {
    super();

    this.difficultyId = diffId;

    loadDifficulty(diffId);
  }

  /**
   * 换成另一个难度 id 并重新加载贴图。
   *
   * 歌曲详情面板里同一块贴图要跟着切难度换图，不能每切一次 `new` 一个（那样 State 里会一直
   * 堆 sprite）。加载不到资源时把 sprite 留在「没图」的状态，调用方据此退回难度名文字 ——
   * 自定义难度（`Akage`、`Lite` …）经常没有对应美术。
   */
  public function setDifficulty(diffId:String):Void
  {
    this.difficultyId = diffId;

    if (animation != null) animation.destroyAnimations();
    @:nullSafety(Off) this.frames = null;
    this.scale.set(1, 1);
    this.offset.set(0, 0);
    this.alpha = 1;
    this.visible = true;

    loadDifficulty(diffId);
  }

  /** 有没有真的加载到图（`false` 时调用方应显示难度名文字）。 */
  public var hasArt(get, never):Bool;

  function get_hasArt():Bool
  {
    return this.frames != null;
  }

  function loadDifficulty(diffId:String):Void
  {
    var assetDiffId:String = diffId;
    while (!Assets.exists(Paths.image('freeplay/freeplay${assetDiffId}')))
    {
      // Remove the last suffix of the difficulty id until we find an asset or there are no more suffixes.
      var assetDiffIdParts:Array<String> = assetDiffId.split('-');
      assetDiffIdParts.pop();
      if (assetDiffIdParts.length == 0)
      {
        // Psych Engine mods ship difficulty art as `images/menudifficulties/<name>.png`, named
        // with the lowercased/dashed difficulty name (see source-p StoryMenuState). Without this a
        // custom difficulty ("Akage", "Extra", "Lite", ...) shows no graphic at all.
        var psychName:String = PsychModHandler.slugify(diffId);
        var psychPath:String = Paths.image('menudifficulties/$psychName');
        if (psychName.length > 0 && Assets.exists(psychPath, openfl.utils.AssetType.IMAGE))
        {
          this.loadGraphic(psychPath);
          return;
        }

        trace('Could not find difficulty asset: freeplay/freeplay${diffId} (from ${diffId})');
        return;
      };
      assetDiffId = assetDiffIdParts.join('-');
    }

    // Check for an XML to use an animation instead of an image.
    if (Assets.exists(Paths.file('images/freeplay/freeplay${assetDiffId}.xml')))
    {
      this.frames = Paths.getSparrowAtlas('freeplay/freeplay${assetDiffId}');
      this.animation.addByPrefix('idle', 'idle0', 24, true);
      if (Preferences.flashingLights) this.animation.play('idle');
    }
    else
    {
      this.loadGraphic(Paths.image('freeplay/freeplay' + assetDiffId));
      trace('Loaded difficulty asset: freeplay/freeplay${assetDiffId} (from ${diffId})');
    }
  }
}
