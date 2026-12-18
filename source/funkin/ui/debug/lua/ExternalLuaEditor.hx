package funkin.ui.debug.lua;

#if (sys && (desktop || windows))
import flixel.FlxG;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.Process;
#end

import funkin.util.FileUtil;

/**
 * 外部 Lua 编辑器（`tools/luaeditor/LuaEditor.exe`）的启动器。
 *
 * ## 为什么是「外部程序」而不是又一个游戏内界面
 *
 * 游戏内的 `PsychLuaEditorState` 已经能改能存，但它受 flixel 文本区限制：没有行号、
 * 没有语法高亮、没有查找。写谱面脚本时这些都是刚需，而在一个全屏 State 里塞一个真正的
 * 代码编辑器不划算 —— 于是正文交给 `tools/luaeditor/` 那个 WinForms 程序，游戏只负责
 * 「把当前脚本丢给它，用户关掉后把文件读回来」。
 *
 * ## 生命周期
 *
 * `sys.io.Process` 是非阻塞的：`open()` 立刻返回，`exitCode(false)` 每帧问一次「跑完没」。
 * 轮询挂一次就不摘（`hookInstalled`），没在跑时直接返回 —— 在 `FlxG.signals.preUpdate`
 * 的回调里 `remove()` 自己会漏掉后面的监听者，这种写法没有那个风险。
 *
 * 编辑器缺失、启动失败都**不抛异常**：返回一句中文原因，由调用方写到状态行。
 */
class ExternalLuaEditor
{
  /** 与 `tools/luaeditor/build.bat` 的产出名一致。 */
  public static inline final EXE_NAME:String = 'LuaEditor.exe';

  /**
   * 编译脚本。玩家（或你自己）第一次点「外部编辑器」时，如果 exe 还不存在，
   * 这里会带着 `quiet` 参数跑一次它，编译完再打开 —— 省掉「先去双击 build.bat」这一步。
   */
  public static inline final BUILD_SCRIPT:String = 'build.bat';

  /**
   * 相对每个搜索根目录的候选位置，按优先级排列。
   *
   * - 仓库里调试/发布构建：`bin` 往上能找到 `tools/luaeditor/`；
   * - 打包发行时有人会把工具目录拷到 exe 旁边（`luaeditor/`），也有人直接放同级；
   * 三种都认，省得玩家为了一个编辑器去翻目录结构。
   */
  static final EXE_CANDIDATES:Array<String> = ['tools/luaeditor/$EXE_NAME', 'luaeditor/$EXE_NAME', EXE_NAME];

  /** 编译脚本的候选位置，和 {@link EXE_CANDIDATES} 一一对应。 */
  static final BUILD_CANDIDATES:Array<String> = ['tools/luaeditor/$BUILD_SCRIPT', 'luaeditor/$BUILD_SCRIPT', BUILD_SCRIPT];

  /** 从游戏目录往上找几层。release 下 exe 在 `export/release/windows/bin`，仓库根在 4 层之上。 */
  static inline final SEARCH_DEPTH:Int = 7;

  #if (sys && (desktop || windows))
  /** 外部编辑器进程（窗口开着时非空）。 */
  static var running:Null<Process> = null;

  /** 编译进程（`build.bat quiet` 跑着时非空）。 */
  static var building:Null<Process> = null;

  /** 编译完之后要打开的脚本。 */
  static var pendingPath:Null<String> = null;

  static var onClosed:Null<Void->Void> = null;
  static var onProblem:Null<String->Void> = null;
  static var hookInstalled:Bool = false;
  #end

  /** 外部编辑器现在是否开着。开着时再按一次不会开出第二个窗口。 */
  public static function isRunning():Bool
  {
    #if (sys && (desktop || windows))
    return running != null;
    #else
    return false;
    #end
  }

  /** 是否正在为第一次使用编译编辑器（界面用它把按钮文案换成「正在编译…」）。 */
  public static function isPreparing():Bool
  {
    #if (sys && (desktop || windows))
    return building != null;
    #else
    return false;
    #end
  }

  /**
   * 找到编辑器可执行文件。
   *
   * 从「游戏 exe 所在目录」逐级向上找 `tools/luaeditor/LuaEditor.exe`，同时把当前工作
   * 目录也算一条链 —— debug 构建的 exe 在 `export/debug/windows/bin`，两种起点都能命中
   * 仓库里的那一份；发布版把 exe 拷到 bin 旁边也能用。
   *
   * @return 绝对路径，找不到为 `null`。
   */
  public static function locate():Null<String>
  {
    #if (sys && (desktop || windows))
    return findFirst(EXE_CANDIDATES);
    #else
    return null;
    #end
  }

  /**
   * 找到编译脚本（`build.bat`）。找不到就没有自举编译，只能提示用户手动双击。
   */
  public static function locateBuild():Null<String>
  {
    #if (sys && (desktop || windows))
    return findFirst(BUILD_CANDIDATES);
    #else
    return null;
    #end
  }

  #if (sys && (desktop || windows))
  static function findFirst(candidates:Array<String>):Null<String>
  {
    for (start in searchRoots())
    {
      var dir:String = start;
      for (_ in 0...SEARCH_DEPTH)
      {
        for (relative in candidates)
        {
          var candidate:String = Path.join([dir, relative]);
          if (FileSystem.exists(candidate)) return candidate;
        }

        var parent:String = Path.directory(dir);
        if (parent == null || parent.length == 0 || parent == dir) break;
        dir = parent;
      }
    }
    return null;
  }
  #end

  /**
   * 用外部编辑器打开一个脚本。
   *
   * 三种结局：
   * - 返回空串且编辑器已经起来：正常路径；
   * - 返回空串但 `isPreparing()` 为真：exe 还不存在，正在跑 `build.bat quiet` 编译，
   *   编译完会自动打开这个脚本（成功与否都会通过 `onProblem` 报一次）；
   * - 返回非空：立刻失败的中文原因。
   *
   * @param path      脚本的绝对路径（相对路径会被转成绝对路径，外部程序的工作目录不一定一样）。
   * @param onDone    编辑器退出后回调，参数无关紧要；在这里重新读盘即可。
   * @param onProblem 编译 / 启动失败的提示。不传就只写 trace。
   */
  public static function open(path:String, ?onDone:Null<Void->Void>, ?onProblem:Null<String->Void>):String
  {
    #if (sys && (desktop || windows))
    if (path == null || path.length == 0) return '没有要打开的脚本路径。';
    if (running != null) return '外部编辑器已经在运行了。';
    if (building != null) return '外部编辑器正在编译，稍等一下。';

    var exe:Null<String> = locate();
    if (exe != null) return launch(exe, path, onDone, onProblem);

    // exe 不存在：先试着自举编译一次。开发环境里这一步几乎总是能成功，
    // 玩家那边则是「点了没反应」和「能用」的区别。
    var build:Null<String> = locateBuild();
    if (build == null)
    {
      return '找不到 $EXE_NAME，也没有 ${'tools/luaeditor/$BUILD_SCRIPT'}。'
        + '请先编译一次编辑器（在 tools/luaeditor 里双击 build.bat），再重试。';
    }

    try
    {
      // `quiet` 让脚本不 pause、不自动启动 —— 它自己启动会把这次要打开的脚本丢掉。
      building = new Process('cmd.exe', ['/c', build, 'quiet']);
    }
    catch (e:Dynamic)
    {
      building = null;
      return '启动编辑器编译失败：$e';
    }

    pendingPath = path;
    onClosed = onDone;
    ExternalLuaEditor.onProblem = onProblem;
    installHook();
    return '';
    #else
    return '外部编辑器只在桌面版可用。';
    #end
  }

  #if (sys && (desktop || windows))
  /** 真正拉起编辑器窗口。 */
  static function launch(exe:String, path:String, ?onDone:Null<Void->Void>, ?onProblem:Null<String->Void>):String
  {
    var absolute:String = path;
    try
    {
      absolute = FileSystem.fullPath(path);
    }
    catch (e:Dynamic)
    {
      // 文件还不存在时 fullPath 会抛，直接用原路径也够用。
    }

    try
    {
      running = new Process(exe, [absolute]);
    }
    catch (e:Dynamic)
    {
      running = null;
      return '启动外部编辑器失败：$e';
    }

    onClosed = onDone;
    ExternalLuaEditor.onProblem = onProblem;
    installHook();
    return '';
  }

  /**
   * 编译失败时给用户看的最后几行日志。
   *
   * `build.bat` 把 csc 的完整输出重定向进 `build.log`，真正的错误行在最末尾（csc 先报
   * 命令行再报文件），所以只取尾部就够，也能保证提示框不会长到看不清。
   */
  static function buildLogTail():String
  {
    var bat:Null<String> = locateBuild();
    if (bat == null) return '';

    var log:String = Path.join([Path.directory(bat), 'build.log']);
    var text:Null<String> = FileUtil.readStringFromPath(log);
    if (text == null || text.length == 0) return '（build.log 是空的，编译器可能根本没跑起来。）';

    var lines:Array<String> = text.split('\n');
    var tail:Array<String> = [];
    for (i in 0...lines.length)
    {
      var line:String = StringTools.trim(lines[lines.length - 1 - i]);
      if (line.length > 0) tail.unshift(line);
      if (tail.length >= 6) break;
    }

    return tail.length > 0 ? '编译器输出：\n' + tail.join('\n') : '';
  }

  static function reportProblem(message:String):Void
  {
    var callback:Null<String->Void> = onProblem;
    onProblem = null;
    if (callback != null)
    {
      callback(message);
    }
    else
    {
      trace(' WARNING '.warning() + '[LuaEditor] $message');
    }
  }
  #end

  /** 关掉还在跑的外部编辑器进程（退出游戏时用；编辑器自己保存过就不会丢东西）。 */
  public static function shutdown():Void
  {
    #if (sys && (desktop || windows))
    onClosed = null;
    onProblem = null;
    pendingPath = null;

    // 编译器比编辑器慢，退出游戏时多半还在跑。别 kill 它 —— 让它把 exe 写完，
    // 下次进来就能直接用；只把句柄放开，不再等它的结果。
    building = null;

    var process:Null<Process> = running;
    running = null;
    if (process == null) return;

    try
    {
      process.close();
    }
    catch (e:Dynamic)
    {
      // 进程已经自己退出了，close 抛异常无所谓。
    }
    #end
  }

  #if (sys && (desktop || windows))
  static function searchRoots():Array<String>
  {
    var roots:Array<String> = [];

    var gameDir:Null<String> = null;
    try
    {
      gameDir = FileUtil.gameDirectory;
    }
    catch (e:Dynamic)
    {
      gameDir = null;
    }

    if (gameDir != null && gameDir.length > 0) roots.push(gameDir);

    try
    {
      var cwd:String = Sys.getCwd();
      if (cwd != null && cwd.length > 0 && !roots.contains(cwd)) roots.push(cwd);
    }
    catch (e:Dynamic)
    {
      // 拿不到工作目录就只按 exe 目录找。
    }

    return roots;
  }

  static function installHook():Void
  {
    if (hookInstalled) return;
    hookInstalled = true;
    FlxG.signals.preUpdate.add(poll);
  }

  /**
   * 每帧问一次进程退出了没。
   *
   * `exitCode(false)` 在 hxcpp 上是 `WaitForSingleObject(handle, 0)` + `STILL_ACTIVE`，
   * 真的是非阻塞；返回 `null` 表示还在跑。
   *
   * 两个阶段共用这一个轮询：先等 `build.bat quiet`，编完再拉起编辑器。
   */
  static function poll():Void
  {
    if (building != null)
    {
      pollBuild();
      return;
    }

    var process:Null<Process> = running;
    if (process == null) return;

    var code:Null<Int> = null;
    try
    {
      code = process.exitCode(false);
    }
    catch (e:Dynamic)
    {
      // 句柄没了（被系统回收 / 已经 close 过），当作已退出处理。
      code = 0;
    }

    if (code == null) return;

    running = null;

    try
    {
      process.close();
    }
    catch (e:Dynamic)
    {
      // 同上，不用管。
    }

    var callback:Null<Void->Void> = onClosed;
    onClosed = null;
    if (callback != null) callback();
  }

  /**
   * 等编译结束。成功就接着打开 `pendingPath`，失败就把日志尾部报回去。
   *
   * 编译失败不该静默：用户点了按钮，最坏的结果是「什么都没发生」—— 那看起来和按钮坏了
   * 一模一样。所以这里一定会通过 `onProblem` 给出一句话。
   */
  static function pollBuild():Void
  {
    var process:Null<Process> = building;
    if (process == null) return;

    var code:Null<Int> = null;
    try
    {
      code = process.exitCode(false);
    }
    catch (e:Dynamic)
    {
      code = 1;
    }

    if (code == null) return;

    building = null;

    try
    {
      process.close();
    }
    catch (e:Dynamic)
    {
      // 进程已经自己退了，close 抛异常无所谓。
    }

    var target:Null<String> = pendingPath;
    pendingPath = null;

    var exe:Null<String> = locate();
    if (exe == null)
    {
      reportProblem('编译外部编辑器失败（退出码 $code）。' + buildLogTail());
      onClosed = null;
      return;
    }

    if (target == null) return;

    // 编译期间保存的回调要重新交给 launch，否则 `onClosed` 会被覆盖成 null，
    // 用户在外部编辑器里改完保存、关掉窗口后，游戏这边就不会重新读盘了。
    var done:Null<Void->Void> = onClosed;

    var problem:String = launch(exe, target, done);
    if (problem.length > 0)
    {
      reportProblem(problem);
    }
  }
  #end
}
