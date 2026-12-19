package funkin.data.song;

import funkin.play.song.Song.SongDifficulty;

/**
 * 谱面引擎版本切换（仿 NovaFlare `Song.chartEngineVersion` / `forceEngineVersion`）。
 *
 * 目前支持 Psych 旧谱面（0.7.x）与新版 `psych_v1` 谱面（1.0.x）的轨道归属解释：
 * - `Pe-1.0.4`：轨道 0-3 固定为玩家，4-7 固定为对手（新版 psych_v1 语义）；
 * - `Pe-0.7.3`：按 `mustHitSection` 翻转轨道（旧版语义）。
 *
 * 切歌时重置为自动检测；Pause 菜单里的「切换引擎」会强制指定并把当前 Psych 歌重新构建。
 */
class ChartEngine
{
  public static inline final ENGINE_PE_073:String = 'Pe-0.7.3';
  public static inline final ENGINE_PE_104:String = 'Pe-1.0.4';
  public static inline final ENGINE_CODENAME:String = 'Codename';
  public static inline final ENGINE_NATIVE:String = 'Funkin-0.8.5';

  public static inline final FORMAT_PE_07:String = 'Pe-0.7.3';
  public static inline final FORMAT_PE_10:String = 'Pe-1.0.x';
  public static inline final FORMAT_CODENAME:String = 'Codename';
  public static inline final FORMAT_NATIVE:String = 'V-Slice';

  /** null = 自动检测；否则强制使用 `Pe-0.7.3` / `Pe-1.0.4`。 */
  public static var forceEngineVersion:Null<String> = null;

  /** 回到菜单 / 切歌时调用：清掉强制版本，恢复自动检测。 */
  public static function reset():Void
  {
    forceEngineVersion = null;
  }

  /** 自动检测格式：带 `psych_v1` 标记的算新版 1.0.x，其余旧式 Psych 谱面算 0.7.3。 */
  public static function detectFormat(format:Null<String>):String
  {
    if (format != null)
    {
      if (format.startsWith('codename')) return FORMAT_CODENAME;
      if (format.startsWith('psych_v1')) return FORMAT_PE_10;
    }
    return FORMAT_PE_07;
  }

  /** 根据检测到的格式 + 强制版本算出当前使用的引擎名。 */
  public static function resolveEngineVersion(detectedFormat:String):String
  {
    if (forceEngineVersion != null) return forceEngineVersion;
    if (detectedFormat == FORMAT_CODENAME) return ENGINE_CODENAME;
    return detectedFormat == FORMAT_PE_10 ? ENGINE_PE_104 : ENGINE_PE_073;
  }

  /** 当前这一局的轨道是否已经把玩家/对手折进轨道号（新版语义）。 */
  public static function resolveLanesFolded(autoFolded:Bool):Bool
  {
    if (forceEngineVersion == ENGINE_PE_104) return true;
    if (forceEngineVersion == ENGINE_PE_073) return false;
    // null / Codename：Codename 直接走自己的源，保留它转换后的自动结果。
    return autoFolded;
  }

  /** 当前谱面是否属于可切换引擎的谱面（Psych / Codename 模组）。 */
  public static function canSwitch(chart:Null<SongDifficulty>):Bool
  {
    if (chart == null) return false;
    final version:String = currentEngineVersion(chart);
    return version == ENGINE_PE_073 || version == ENGINE_PE_104 || version == ENGINE_CODENAME;
  }

  public static function currentEngineVersion(chart:Null<SongDifficulty>):String
  {
    if (chart == null) return ENGINE_NATIVE;
    final version:Null<String> = chart.engineVersion;
    return (version != null && version.length > 0) ? version : ENGINE_NATIVE;
  }

  public static function currentFormat(chart:Null<SongDifficulty>):String
  {
    if (chart == null) return FORMAT_NATIVE;
    final format:Null<String> = chart.detectedFormat;
    return (format != null && format.length > 0) ? format : FORMAT_NATIVE;
  }

  /**
   * 下一次切换会用到的引擎名。
   *
   * - 普通 Psych 谱面：`Pe-1.0.4` ↔ `Pe-0.7.3`；
   * - Codename 模组谱面：`Codename`（直接切到 Codename 源）→ `Pe-1.0.4` → `Pe-0.7.3` → `Codename`。
   */
  public static function nextEngineVersion(chart:Null<SongDifficulty>):String
  {
    final current:String = currentEngineVersion(chart);
    final isCodename:Bool = chart != null && currentFormat(chart) == FORMAT_CODENAME;

    if (current == ENGINE_CODENAME) return ENGINE_PE_104;
    if (current == ENGINE_PE_104) return ENGINE_PE_073;
    // 当前是 Pe-0.7.3：Codename 谱面绕回 Codename 源，其余回到 Pe-1.0.4。
    return isCodename ? ENGINE_CODENAME : ENGINE_PE_104;
  }

  /** 强制切到另一个 Psych 引擎版本，返回新版本名。 */
  public static function toggleEngineVersion(chart:Null<SongDifficulty>):String
  {
    final next:String = nextEngineVersion(chart);
    forceEngineVersion = next;
    return next;
  }
}
