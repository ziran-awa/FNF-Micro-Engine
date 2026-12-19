package funkin.system;

import haxe.Json;
import sys.FileSystem;
import sys.io.File;
import funkin.data.song.ChartEngine;
import funkin.play.PlayState;
import funkin.play.PlayState.PlayStateParams;
import funkin.play.CodenamePlayState;

/**
 * 引擎运行模式（仿 NovaFlare 的 `OriginFunkinConfig` + `CodeNameMode`）。
 *
 * 配置文件：`Funkin/chain.json`
 * ```json
 * { "preferredMode": "auto", "requestedMode": null }
 * ```
 * - `auto` / `novaflare`：默认使用本体的 `funkin.play.PlayState`；
 * - `codename`：直接切到 Codename PlayState（`funkin.play.CodenamePlayState`）；
 * - 即使配置为 auto，只要当前歌曲被识别为 Codename 源，也会直接走 Codename PlayState。
 */
class EngineMode
{
  public static inline final MODE_AUTO:String = 'auto';
  public static inline final MODE_NOVAFLARE:String = 'novaflare';
  public static inline final MODE_ORIGIN:String = 'origin';
  public static inline final MODE_CODENAME:String = 'codename';

  /** 写入 `chain.json` 的首选模式。 */
  public static var preferredMode:String = MODE_AUTO;

  /** 单次请求模式（仿 `chain.json` 的 requestedMode，存在时覆盖 preferredMode）。 */
  public static var requestedMode:Null<String> = null;

  /** 检测到的外部 Codename 运行目录（`Funkin/CodeName` 或 `CodeName`），不存在为 null。 */
  public static var codeNameRoot:Null<String> = null;

  /** Codename 资源根目录（`<codeNameRoot>/assets`）。 */
  public static var codeNameAssetsRoot:Null<String> = null;

  static var detected:Bool = false;

  /** 读取 `Funkin/chain.json` 并检测外部 Codename 目录（只做一次，`force` 可重读）。 */
  public static function detect(force:Bool = false):Void
  {
    if (detected && !force) return;
    detected = true;

    preferredMode = MODE_AUTO;
    requestedMode = null;

    // 直接使用打包入 source-codename 的 NovaFlare 原版配置 / 识别代码。
    originfunkin.OriginFunkinConfig.load(force);
    preferredMode = originfunkin.OriginFunkinConfig.preferredMode;

    #if sys
    final path:String = chainPath();
    if (FileSystem.exists(path))
    {
      try
      {
        final raw:Dynamic = Json.parse(File.getContent(path));
        final rawRequested:Null<String> = raw != null ? cast raw.requestedMode : null;
        if (rawRequested != null && rawRequested.length > 0) requestedMode = rawRequested;
      }
      catch (e:Dynamic)
      {
        // 配置文件损坏按 auto 处理。
      }
    }
    #end

    // 复用 NovaFlare 的 CodeNameMode 定位 + 布局校验；通过后执行 prepare 建立 mods-codename/addons 路径。
    codenamechain.CodeNameMode.detect();
    codeNameRoot = codenamechain.CodeNameMode.root;
    codeNameAssetsRoot = codenamechain.CodeNameMode.assetsRoot;
    if (codenamechain.CodeNameMode.active) codenamechain.CodeNameMode.prepare();
    else
    {
      // 兼容旧行为：没有完整 Codename 运行时的情况下仍探测 CodeName 目录用于识别。
      #if sys
      codeNameRoot = locateCodeNameRoot();
      codeNameAssetsRoot = codeNameRoot != null ? haxe.io.Path.join([codeNameRoot, 'assets']) : null;
      #end
    }
  }

  /** 打包后的 Codename 模组目录（`<CodeName>/mods-codename/`），prepare 成功后有效。 */
  public static function codeNameModRoot():Null<String>
  {
    detect();
    return codenamechain.CodeNameMode.preparedModRoot;
  }

  /** 打包后的 Codename addons 目录。 */
  public static function codeNameAddonRoot():Null<String>
  {
    detect();
    return codenamechain.CodeNameMode.preparedAddonRoot;
  }

  static function chainPath():String
  {
    #if sys
    final cwd:String = Sys.getCwd();
    final folder:String = haxe.io.Path.join([cwd, 'Funkin']);
    if (FileSystem.exists(folder) && FileSystem.isDirectory(folder)) return haxe.io.Path.join([folder, 'chain.json']);
    return haxe.io.Path.join([cwd, 'chain.json']);
    #else
    return '';
    #end
  }

  static function locateCodeNameRoot():Null<String>
  {
    #if sys
    final cwd:String = Sys.getCwd();
    final candidates:Array<String> = [
      haxe.io.Path.join([cwd, 'Funkin', 'CodeName']),
      haxe.io.Path.join([cwd, 'CodeName']),
      haxe.io.Path.join([cwd, '..', 'Funkin', 'CodeName']),
      haxe.io.Path.join([cwd, '..', 'CodeName'])
    ];
    for (candidate in candidates)
    {
      if (FileSystem.exists(candidate) && FileSystem.isDirectory(candidate))
      {
        // 仿 NovaFlare 的 validateLayout：至少要有 assets 目录。
        final assets:String = haxe.io.Path.join([candidate, 'assets']);
        if (FileSystem.exists(assets) && FileSystem.isDirectory(assets)) return candidate;
      }
    }
    #end
    return null;
  }

  /** 当前是否请求 Codename 运行时。 */
  public static function isCodeNameRequested():Bool
  {
    detect();
    return requestedMode == MODE_CODENAME || preferredMode == MODE_CODENAME;
  }

  /** 当前是否处于 Codename 运行时（请求 Codename，或外部 Codename 目录有效且请求）。 */
  public static function isCodeNameRuntimeActive():Bool
  {
    return isCodeNameRequested();
  }

  /**
   * 写入模式请求到 `chain.json`（仿 `requestOrigin()` / `requestCodeName()`）。
   * `persist` 为 false 时只改内存状态，不落盘。
   */
  public static function requestMode(mode:String, persist:Bool = true):Void
  {
    detect();
    requestedMode = mode == MODE_AUTO ? null : mode;
    preferredMode = mode == MODE_AUTO ? MODE_AUTO : mode;
    if (!persist) return;

    #if sys
    // 持久化走打包进来的 NovaFlare OriginFunkinConfig（写 chain.json）。
    switch (mode)
    {
      case MODE_CODENAME:
        originfunkin.OriginFunkinConfig.requestCodeName();
      case MODE_ORIGIN:
        originfunkin.OriginFunkinConfig.requestOrigin();
      case MODE_NOVAFLARE:
        originfunkin.OriginFunkinConfig.requestNovaFlare();
      default:
        try
        {
          final path:String = chainPath();
          final folder:String = haxe.io.Path.directory(path);
          if (!FileSystem.exists(folder)) FileSystem.createDirectory(folder);
          File.saveContent(path, Json.stringify({version: 2, preferredMode: MODE_AUTO}, null, '  '));
        }
        catch (e:Dynamic) {}
    }
    #end
  }

  /** 当前歌曲是否应该直接使用 Codename 的 PlayState 路线。 */
  public static function shouldUseCodenameState(params:PlayStateParams):Bool
  {
    detect();

    // Pause 里切过引擎版本时以强制版本为准：切到 Pe 版本就回本体 PlayState，
    // 切回 Codename 才继续走 Codename 源（对应 NovaFlare 里重新启动到另一套运行时）。
    if (ChartEngine.forceEngineVersion != null)
    {
      return ChartEngine.forceEngineVersion == ChartEngine.ENGINE_CODENAME;
    }

    if (isCodeNameRequested()) return true;

    final song = params.targetSong;
    if (song == null) return false;

    // 仿 NovaFlare：按「模组所属引擎」直接切换。只要这首歌来自 Codename 模组，
    // 即使谱面被转换层包装过，也直接构造 CodenamePlayState。
    if (isCodenameModSong(song.id)) return true;

    final difficulty:String = params.targetDifficulty ?? 'normal';
    final variation:String = params.targetVariation ?? 'default';
    final chart = song.getDifficulty(difficulty, variation);
    if (chart == null) return false;

    // 模组元数据也记录了来源引擎（`Codename Engine mod (...)`），作为索引缺失时的兜底。
    if (chart.generatedBy != null && StringTools.startsWith(chart.generatedBy.toLowerCase(), 'codename engine mod')) return true;

    return ChartEngine.currentEngineVersion(chart) == ChartEngine.ENGINE_CODENAME;
  }

  /** 该歌曲 id 是否来自已安装的 Codename 模组。 */
  public static function isCodenameModSong(songId:Null<String>):Bool
  {
    if (songId == null || songId.length == 0) return false;

    final entry = funkin.modding.PsychModHandler.psychSongs.get(songId);
    if (entry == null || entry.modFolder == null || entry.modFolder.length == 0) return false;

    return funkin.modding.ModRegistry.isCodename(entry.modFolder);
  }

  /**
   * 仿 NovaFlare 的直接切换：根据识别结果选择并构造对应的 PlayState 类，
   * 不经过谱面转换层兜底到本体 PlayState。
   */
  public static function createPlayState(params:PlayStateParams, ?onConstruct:PlayState->Void):PlayState
  {
    final useCodename:Bool = shouldUseCodenameState(params);
    final state:PlayState = useCodename ? new CodenamePlayState(params) : new PlayState(params);
    if (onConstruct != null) onConstruct(state);
    return state;
  }

  /** 当前实际使用的 PlayState 源名称，方便 Pause / 调试显示。 */
  public static function activePlayStateName():String
  {
    return CodenamePlayState.codenameStateActive ? ChartEngine.ENGINE_CODENAME : ChartEngine.ENGINE_NATIVE;
  }
}
