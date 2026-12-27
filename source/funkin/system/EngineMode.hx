package funkin.system;

import haxe.Json;
import sys.FileSystem;
import sys.io.File;
import funkin.data.song.ChartEngine;
import funkin.play.CodenamePlayState;
import funkin.play.PlayState;
import funkin.play.PlayState.PlayStateParams;

/**
 * 全局引擎模式（仿 NovaFlare 的全局切换思路，但前端始终使用当前修改的 `source`）。
 *
 * 配置文件：`Funkin/chain.json`
 * ```json
 * { "preferredMode": "source" }
 * ```
 * - `source`：本体引擎路线，使用 `funkin.play.PlayState`；
 * - `codename`：全局切换到 Codename 引擎路线，使用 `funkin.play.CodenamePlayState`。
 *
 * 选择写入配置后需要重启游戏才会生效（Pause 内的临时引擎切换仍可通过
 * `ChartEngine.forceEngineVersion` 立即覆盖当前歌曲）。
 */
class EngineMode
{
  public static inline final MODE_SOURCE:String = 'source';
  /** 兼容旧代码里对 auto 模式的命名。 */
  public static inline final MODE_AUTO:String = MODE_SOURCE;
  public static inline final MODE_CODENAME:String = 'codename';
  public static inline final MODE_PSYCH_SOURCE:String = 'psychsource';

  /** 写入 `chain.json` 的首选模式。 */
  public static var preferredMode:String = MODE_SOURCE;

  /** 启动时读取到的单次请求模式（保留用于配置兼容）。 */
  public static var requestedMode:Null<String> = null;

  /** 检测到的外部 Codename 资源目录（`Funkin/CodeName` 或 `CodeName`），不存在为 null。 */
  public static var codeNameRoot:Null<String> = null;

  /** Codename 资源根目录（`<codeNameRoot>/assets`）。 */
  public static var codeNameAssetsRoot:Null<String> = null;

  static var detected:Bool = false;

  /** 读取 `Funkin/chain.json` 并检测外部 Codename 目录（只做一次，`force` 可重读）。 */
  public static function detect(force:Bool = false):Void
  {
    if (detected && !force) return;
    detected = true;

    preferredMode = MODE_SOURCE;
    requestedMode = null;

    #if sys
    final path:String = chainPath();
    if (FileSystem.exists(path))
    {
      try
      {
        final raw:Dynamic = Json.parse(File.getContent(path));
        final rawPreferred:Null<String> = raw != null ? cast raw.preferredMode : null;
        final rawRequested:Null<String> = raw != null ? cast raw.requestedMode : null;
        preferredMode = normalizeMode(rawPreferred);
        if (rawRequested != null && rawRequested.length > 0) requestedMode = normalizeMode(rawRequested);

        // requestedMode 如果存在则临时覆盖 preferredMode（与 NovaFlare chain.json 语义一致）。
        if (requestedMode != null) preferredMode = requestedMode;
      }
      catch (e:Dynamic)
      {
        // 配置文件损坏按 source 处理。
      }
    }

    codeNameRoot = locateCodeNameRoot();
    codeNameAssetsRoot = codeNameRoot != null ? haxe.io.Path.join([codeNameRoot, 'assets']) : null;
    #end
  }

  static function normalizeMode(mode:Null<String>):String
  {
    if (mode == null) return MODE_SOURCE;
    final lowered:String = mode.toLowerCase();
    if (lowered == MODE_CODENAME) return MODE_CODENAME;
    if (lowered == MODE_PSYCH_SOURCE || lowered == 'psych' || lowered == 'psych_source' || lowered == 'psychengine')
      return MODE_PSYCH_SOURCE;
    // 旧配置里的 auto / novaflare / origin 等值统一视为本体 source。
    return MODE_SOURCE;
  }

  /** 当前全局引擎模式（`source` 或 `codename`）。 */
  public static function currentMode():String
  {
    detect();
    return preferredMode;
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
    // 移动端 / 新布局：CodeName/assets 与 mods 同级放在共享目录中时优先使用。
    final sharedRoot:Null<String> = funkin.system.MobileSourceAssets.findRoot('CodeName');
    if (sharedRoot != null) return sharedRoot;

    final cwd:String = Sys.getCwd();
    final candidates:Array<String> = [
      haxe.io.Path.join([cwd, 'Funkin', 'CodeName']),
      haxe.io.Path.join([cwd, 'CodeName']),
      haxe.io.Path.join([cwd, 'CodeNameRuntime', 'CodeName']),
      haxe.io.Path.join([cwd, '..', 'Funkin', 'CodeName']),
      haxe.io.Path.join([cwd, '..', 'CodeName']),
      haxe.io.Path.join([cwd, '..', 'CodeNameRuntime', 'CodeName'])
    ];
    for (candidate in candidates)
    {
      if (FileSystem.exists(candidate) && FileSystem.isDirectory(candidate))
      {
        final assets:String = haxe.io.Path.join([candidate, 'assets']);
        if (FileSystem.exists(assets) && FileSystem.isDirectory(assets)) return candidate;
      }
    }
    #end
    return null;
  }

  /** 当前全局模式是否为 Codename 引擎。 */
  public static function isCodeNameRequested():Bool
  {
    detect();
    return preferredMode == MODE_CODENAME;
  }

  /** 当前全局模式是否为 Psych 源码引擎。 */
  public static function isPsychSourceRequested():Bool
  {
    detect();
    return preferredMode == MODE_PSYCH_SOURCE;
  }

  /** 当前模式是否限制只能运行对应引擎格式的歌曲（Psych 源码 / Codename）。 */
  public static function isCurrentModeRestricted():Bool
  {
    final mode:String = currentMode();
    return mode == MODE_PSYCH_SOURCE || mode == MODE_CODENAME;
  }

  /** 查询歌曲所属模组的格式；V-Slice / 找不到归属时返回 null。 */
  public static function songFormat(songId:Null<String>):Null<funkin.modding.ModFormat>
  {
    if (songId == null || songId.length == 0) return null;
    final modFolder:Null<String> = funkin.modding.PsychModHandler.psychSongModFolder(songId);
    if (modFolder == null) return null;
    final info = funkin.modding.ModRegistry.get(modFolder);
    return info != null ? info.format : null;
  }

  /**
   * 当前引擎模式能否运行这首歌：
   * - Psych 源码模式只允许 Psych 格式模组的歌曲（不运行 V-Slice / Codename）。
   * - Codename 模式只允许 Codename 格式模组的歌曲（不运行 V-Slice / Psych）。
   * - 本体 source 模式不限制。
   */
  public static function canRunSongInCurrentMode(songId:Null<String>):Bool
  {
    final mode:String = currentMode();
    if (mode == MODE_PSYCH_SOURCE) return songFormat(songId) == funkin.modding.ModFormat.Psych;
    if (mode == MODE_CODENAME) return songFormat(songId) == funkin.modding.ModFormat.Codename;
    return true;
  }

  /**
   * 写入全局模式到 `chain.json`。
   * `persist` 为 false 时只改内存状态，不落盘（用于 Pause 内临时切引擎）。
   */
  public static function requestMode(mode:String, persist:Bool = true):Void
  {
    detect();
    final normalized:String = normalizeMode(mode);
    preferredMode = normalized;
    requestedMode = normalized == MODE_SOURCE ? null : normalized;
    if (!persist) return;

    #if sys
    try
    {
      final path:String = chainPath();
      final folder:String = haxe.io.Path.directory(path);
      if (!FileSystem.exists(folder)) FileSystem.createDirectory(folder);
      File.saveContent(path, Json.stringify({version: 2, preferredMode: normalized}, null, '  '));
    }
    catch (e:Dynamic)
    {
      // 配置写入失败不影响本次内存模式的切换。
    }
    #end
  }

  /**
   * 查找配套的 CNE 运行时可执行文件（路线 2：双运行时）。
   * 约定放在 Funkin.exe 同级的 `CodeNameRuntime/` 目录下。
   */
  public static function companionRuntimePath():Null<String>
  {
    #if sys
    final exeDir:String = haxe.io.Path.directory(Sys.programPath());
    final candidates:Array<String> = [
      haxe.io.Path.join([exeDir, 'CodeNameRuntime', 'NovaFlare Engine.exe']),
      haxe.io.Path.join([exeDir, 'CodeNameRuntime', 'FunkinCNE.exe']),
      haxe.io.Path.join([exeDir, 'CodeNameRuntime', 'CodenameEngine.exe'])
    ];
    for (candidate in candidates)
    {
      if (FileSystem.exists(candidate) && !FileSystem.isDirectory(candidate)) return candidate;
    }
    #end
    return null;
  }

  /**
   * 把当前前端选中的歌曲解析成 CNE 运行时需要的启动参数。
   * CNE 的 `Chart.parse()` 用的是 `songs/` 下的真实文件夹名，而不是 V-Slice 的 slug。
   */
  public static function resolveCompanionSong(params:PlayStateParams):{song:String, difficulty:String, variation:Null<String>, modFolder:Null<String>}
  {
    final songObj = params != null ? params.targetSong : null;
    var songKey:String = songObj != null ? songObj.id : '';
    var modFolder:Null<String> = null;

    if (songObj != null)
    {
      modFolder = funkin.modding.PsychModHandler.psychSongModFolder(songObj.id);
      if (modFolder != null && modFolder.length > 0)
      {
        final displayName:String = songObj.songName;
        final folder:Null<String> = funkin.modding.CodenameModHandler.songFolder(modFolder, displayName);
        if (folder != null && folder.length > 0)
        {
          songKey = folder;
        }
        else
        {
          final entry = funkin.modding.PsychModHandler.psychSongs.get(songObj.id);
          if (entry != null)
          {
            final byName:Null<String> = funkin.modding.CodenameModHandler.songFolder(modFolder, entry.name);
            if (byName != null && byName.length > 0) songKey = byName;
            else if (entry.name != null && entry.name.length > 0) songKey = funkin.modding.PsychModHandler.formatToSongPath(entry.name);
          }
        }
      }
    }

    final diff:String = (params != null && params.targetDifficulty != null && params.targetDifficulty.length > 0)
      ? params.targetDifficulty
      : funkin.util.Constants.DEFAULT_DIFFICULTY;
    var variation:Null<String> = params != null ? params.targetVariation : null;
    if (variation != null && (variation.length == 0 || variation == funkin.util.Constants.DEFAULT_VARIATION)) variation = null;

    return {song: songKey, difficulty: diff, variation: variation, modFolder: modFolder};
  }

  /**
   * 以当前 Codename 引擎模式启动配套 CNE 运行时并返回是否成功。
   * 传入歌曲参数时会跳过 CNE 菜单直接进入指定歌曲的 CNE 原版 PlayState。
   */
  public static function launchCompanionRuntime(?song:String, ?difficulty:String, ?variation:String, ?modFolder:String):Bool
  {
    #if sys
    final exe:String = companionRuntimePath();
    if (exe == null) return false;

    final dir:String = haxe.io.Path.directory(exe);
    try
    {
      // NovaFlare 的 OriginFunkinConfig 读取 `<exe 目录>/Funkin/chain.json`。
      final funkinDir:String = haxe.io.Path.join([dir, 'Funkin']);
      if (!FileSystem.exists(funkinDir)) FileSystem.createDirectory(funkinDir);
      final payload:String = Json.stringify({version: 2, preferredMode: MODE_CODENAME}, null, '  ');
      File.saveContent(haxe.io.Path.join([funkinDir, 'chain.json']), payload);
      File.saveContent(haxe.io.Path.join([dir, 'chain.json']), payload);

      // CNE 的 ModsFolder 指向 CodeName/mods-codename；把当前歌曲所属的 Codename 模组挂进去，
      // 并通过 autoload.txt 让 CNE 的 Main 启动时直接加载这个模组。
      final modsDir:String = haxe.io.Path.join([dir, 'CodeName', 'mods-codename']);
      if (!FileSystem.exists(modsDir)) FileSystem.createDirectory(modsDir);

      final autoloadPath:String = haxe.io.Path.join([modsDir, 'autoload.txt']);
      if (modFolder != null && modFolder.length > 0)
      {
        final ourModsRoot:String = haxe.io.Path.join([haxe.io.Path.directory(Sys.programPath()), 'mods']);
        final targetDir:String = haxe.io.Path.join([ourModsRoot, modFolder]);
        final linkDir:String = haxe.io.Path.join([modsDir, modFolder]);
        if (FileSystem.exists(targetDir) && FileSystem.isDirectory(targetDir))
        {
          if (!FileSystem.exists(linkDir))
          {
            // Windows 目录联接不需要管理员权限，且能让主工程 mods/ 与 CNE 共享同一份模组。
            Sys.command('cmd.exe', ['/c', 'mklink', '/J', linkDir, targetDir]);
          }
          File.saveContent(autoloadPath, modFolder);
        }
      }
      else if (FileSystem.exists(autoloadPath))
      {
        FileSystem.deleteFile(autoloadPath);
      }

      // 把目标歌曲写入一次性启动文件，CNE 运行时启动时读取后删除。
      final launchJson:String = Json.stringify({
        song: song,
        difficulty: difficulty,
        variation: variation,
        opponentMode: false,
        coopMode: false
      });
      File.saveContent(haxe.io.Path.join([dir, 'cne_launch.json']), launchJson);
    }
    catch (e:Dynamic) {}

    final safeDir:String = StringTools.replace(dir, '"', '');
    final safeExe:String = StringTools.replace(exe, '"', '');
    Sys.command('cmd.exe', ['/c', 'start', '', '/D', safeDir, safeExe]);
    return true;
    #end
    return false;
  }

  /** 当前歌曲是否应该直接使用 Codename 的 PlayState 路线。 */
  public static function shouldUseCodenameState(params:PlayStateParams):Bool
  {
    detect();

    // Pause 里切过引擎版本时以强制版本为准；否则由全局引擎模式决定。
    if (ChartEngine.forceEngineVersion != null)
    {
      return ChartEngine.forceEngineVersion == ChartEngine.ENGINE_CODENAME;
    }

    return isCodeNameRequested();
  }

  /** 根据当前全局 / 临时模式构造对应的 PlayState。 */
  public static function createPlayState(params:PlayStateParams, ?onConstruct:PlayState->Void):PlayState
  {
    final state:PlayState = shouldUseCodenameState(params) ? new CodenamePlayState(params) : new PlayState(params);
    if (onConstruct != null) onConstruct(state);
    return state;
  }

  /** 当前实际使用的 PlayState 源名称，方便 Pause / 调试显示。 */
  public static function activePlayStateName():String
  {
    return CodenamePlayState.codenameStateActive ? ChartEngine.ENGINE_CODENAME : ChartEngine.ENGINE_NATIVE;
  }
}
