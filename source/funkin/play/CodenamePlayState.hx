package funkin.play;

import funkin.data.song.ChartEngine;
import funkin.play.PlayState.PlayStateParams;

/**
 * 全局 Codename 引擎模式对应的 PlayState。
 *
 * 由 `funkin.system.EngineMode.createPlayState()` 在全局模式为 `codename` 时直接构造，
 * 不经过任何外部兼容桥接层。
 */
class CodenamePlayState extends PlayState
{
  /** 当前是否运行在 Codename 引擎 PlayState。 */
  public static var codenameStateActive:Bool = false;

  public function new(?params:PlayStateParams)
  {
    if (ChartEngine.forceEngineVersion == null)
    {
      ChartEngine.forceEngineVersion = ChartEngine.ENGINE_CODENAME;
    }
    super(params);
  }

  override function create():Void
  {
    codenameStateActive = true;
    super.create();
  }

  override function destroy():Void
  {
    codenameStateActive = false;
    super.destroy();
  }
}
