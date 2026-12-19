package funkin.play;

import funkin.play.PlayState.PlayStateParams;
import funkin.data.song.ChartEngine;
import funkin.system.EngineMode;

/**
 * Codename 源对应的 PlayState（仿 NovaFlare 的 `codename.funkin.game.PlayState`）。
 *
 * 由 `EngineMode.createPlayState()` 在识别到 Codename 模组或处于 Codename 模式时直接构造；
 * 使用统一的玩奏逻辑，但在进入时强制保留 Codename 源语义，并标记当前运行在 Codename 路线。
 */
class CodenamePlayState extends PlayState
{
  /** 当前是否运行在 Codename 源 PlayState。 */
  public static var codenameStateActive:Bool = false;

  public function new(?params:PlayStateParams)
  {
    // 进入 Codename PlayState 时直接切到 Codename 源解释（轨道归属保持 Codename 转换结果）。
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
