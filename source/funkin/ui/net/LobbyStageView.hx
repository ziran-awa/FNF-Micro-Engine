package funkin.ui.net;

#if sys
import flixel.FlxG;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.data.stage.StageRegistry;
import funkin.modding.events.ScriptEvent;
import funkin.modding.events.ScriptEventDispatcher;
import funkin.modding.events.ScriptEventType;
import funkin.play.character.BaseCharacter;
import funkin.play.character.BaseCharacter.CharacterType;
import funkin.play.stage.Stage;
import funkin.util.Constants;

/**
 * 联机大厅里的「舞台 + 双方角色」（仿 Psych Online 的 `RoomState` + `LobbyCharacter`）。
 *
 * 为什么不自己摆坐标：舞台的 `characters.bf/dad` 是带 `cameraOffsets`、`zIndex` 的
 * 一整套数据，角色本身还有缩放/锚点差异（Psych 按角、V-Slice 按脚）。直接复用
 * `Stage.addCharacter()` 才能让大厅里的站位和真正开歌时一致。
 *
 * 与 `PlayState` 的差别：
 * - 不建 Strumline / 血条 / 音频，只保留背景和两侧 idle 角色；
 * - 不跑谱面脚本，dispatch 只发 `CREATE` / `DESTROY` 让 Stage 自己 build 与清理；
 * - beat 由大厅手动喂（大厅没有歌曲音频，`Conductor` 不前进）。
 */
class LobbyStageView
{
  public var stage:Null<Stage> = null;
  public var player:Null<BaseCharacter> = null;
  public var opponent:Null<BaseCharacter> = null;

  /** 上一次载入的「舞台 + 两侧角色」签名，用来避免每帧重建。 */
  var signature:String = '';

  public function new() {}

  /** 当前是否已经有舞台（大厅用来决定要不要 add 到 State）。 */
  public var hasStage(get, never):Bool;

  inline function get_hasStage():Bool
  {
    return stage != null;
  }

  /**
   * 这套参数（舞台 + 两侧角色）是否已经在场。
   *
   * 大厅每帧都会刷新状态，所以这里先比对签名，一样就直接返回。
   */
  public function matches(stageId:String, playerId:String, opponentId:String):Bool
  {
    return signature == buildSignature(stageId, playerId, opponentId) && stage != null;
  }

  static function buildSignature(stageId:String, playerId:String, opponentId:String):String
  {
    final sid:String = (stageId == null || stageId.length == 0) ? Constants.DEFAULT_STAGE : stageId;
    final pid:String = (playerId == null || playerId.length == 0) ? 'bf' : playerId;
    final oid:String = (opponentId == null || opponentId.length == 0) ? 'dad' : opponentId;
    return '$sid|$pid|$oid';
  }

  /**
   * 载入舞台与两侧角色。
   *
   * ★ 为什么先发 `DESTROY` 再 `CREATE`：`StageRegistry` 缓存的是**实例**，
   * `PlayState` 用完只 `kill()`（props 留在 group 里）。直接 `revive()` + `CREATE`
   * 会把 props 再建一遍，背景叠两层、显存翻倍。`onDestroy` 才是硬清理。
   */
  public function apply(stageId:String, playerId:String, opponentId:String):Void
  {
    signature = buildSignature(stageId, playerId, opponentId);

    final sid:String = (stageId == null || stageId.length == 0) ? Constants.DEFAULT_STAGE : stageId;
    final pid:String = (playerId == null || playerId.length == 0) ? 'bf' : playerId;
    final oid:String = (opponentId == null || opponentId.length == 0) ? 'dad' : opponentId;

    teardown();

    var st:Null<Stage> = StageRegistry.instance.fetchEntry(sid);
    if (st == null && sid != Constants.DEFAULT_STAGE) st = StageRegistry.instance.fetchEntry(Constants.DEFAULT_STAGE);
    if (st == null) return;

    ScriptEventDispatcher.callEvent(st, new ScriptEvent(ScriptEventType.DESTROY, false));
    st.revive();
    st.beginSong();
    ScriptEventDispatcher.callEvent(st, new ScriptEvent(ScriptEventType.CREATE, false));

    stage = st;

    player = buildCharacter(pid, 'bf');
    opponent = buildCharacter(oid, 'dad');

    if (player != null) st.addCharacter(player, CharacterType.BF);
    if (opponent != null) st.addCharacter(opponent, CharacterType.DAD);
  }

  /**
   * 建角色。模组角色没装 / id 写错时退到默认那位，
   * 不然大厅会因为一个人选了对方没有的角色而整个空掉。
   */
  static function buildCharacter(id:String, fallback:String):Null<BaseCharacter>
  {
    final wanted:Null<BaseCharacter> = CharacterDataParser.fetchCharacter(id);
    if (wanted != null) return wanted;
    if (id != fallback) return CharacterDataParser.fetchCharacter(fallback);
    return null;
  }

  /** 每个节拍让两侧角色摆一下 idle（大厅没有歌曲音频，只能手动喂）。 */
  public function beat():Void
  {
    player?.dance();
    opponent?.dance();
  }

  /**
   * 相机应该看的位置：两侧角色的中点 + 脚底高度。
   *
   * 返回的是「世界坐标」的点，调用方自己换算成 `scroll`（还要考虑 zoom）。
   */
  public function focus(feetAnchor:Float = 0.86):{x:Float, y:Float}
  {
    if (player == null && opponent == null) return {x: 640, y: 360};

    var midX:Float = 640;
    if (player != null && opponent != null) midX = (player.x + player.width * 0.5 + opponent.x + opponent.width * 0.5) * 0.5;
    else if (player != null) midX = player.x + player.width * 0.5;
    else midX = opponent.x + opponent.width * 0.5;

    var feet:Float = 720;
    if (player != null && opponent != null) feet = Math.max(player.y + player.height, opponent.y + opponent.height);
    else if (player != null) feet = player.y + player.height;
    else feet = opponent.y + opponent.height;

    return {x: midX, y: feet};
  }

  /** 撤掉舞台与角色。调用方负责把它从 State 里 `remove` 掉。 */
  public function teardown():Void
  {
    signature = '';

    if (stage != null)
    {
      // `onDestroy` 会 kill 自己并销毁 props / 角色，把缓存实例恢复成「干净」状态，
      // 这样下次 PlayState（或再次进大厅）重建时不会叠层。
      ScriptEventDispatcher.callEvent(stage, new ScriptEvent(ScriptEventType.DESTROY, false));
      stage = null;
    }

    player = null;
    opponent = null;
  }
}
#end
