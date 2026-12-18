package funkin.util.logging;

import openfl.Lib;
import openfl.events.UncaughtErrorEvent;
import flixel.util.FlxSignal.FlxTypedSignal;
import flixel.FlxG.FlxRenderMethod;

/**
 * A custom crash handler that writes to a log file and displays a message box.
 */
@:nullSafety
class CrashHandler
{
  /**
   * Where crash reports are written.
   *
   * Relative on desktop (next to the executable, next to its `logs/` sibling). **Absolute on
   * Android**: the working directory there is the APK root and is read-only, so creating `logs`
   * throws — inside the crash handler itself, which means the report is lost and the app just
   * vanishes. `applicationStorageDirectory` is always writable.
   */
  public static final LOG_FOLDER:String = #if android
    lime.system.System.applicationStorageDirectory + 'logs'
  #else
    'logs'
  #end;

  /**
   * Called before exiting the game when a standard error occurs, like a thrown exception.
   * @param message The error message.
   */
  public static var errorSignal(default, null):FlxTypedSignal<String->Void> = new FlxTypedSignal<String->Void>();

  /**
   * Called before exiting the game when a critical error occurs, like a stack overflow or null object reference.
   * CAREFUL: The game may be in an unstable state when this is called.
   * @param message The error message.
   */
  public static var criticalErrorSignal(default, null):FlxTypedSignal<String->Void> = new FlxTypedSignal<String->Void>();

  /**
   * Initializes
   */
  public static function initialize():Void
  {
    trace('[LOG] 正在启用标准未捕获异常处理器…');
    Lib.current.loaderInfo.uncaughtErrorEvents.addEventListener(UncaughtErrorEvent.UNCAUGHT_ERROR, onUncaughtError);

    #if cpp
    trace('[LOG] 正在启用 C++ 致命错误处理器…');
    untyped __global__.__hxcpp_set_critical_error_handler(onCriticalError);
    #end
  }

  /**
   * Called when an uncaught error occurs.
   * This handles most thrown errors, and is sufficient to handle everything alone on HTML5.
   * @param error Information on the error that was thrown.
   */
  static function onUncaughtError(error:UncaughtErrorEvent):Void
  {
    try
    {
      errorSignal.dispatch(generateErrorMessage(error));

      try
      {
        #if sys
        logError(error);
        #end
      }
      catch (e:Dynamic)
      {
        trace('记录崩溃日志时又出错了：' + e);
      }

      displayError(error);
    }
    catch (e:Dynamic)
    {
      trace('处理崩溃时又出错了：' + e);
    }

    #if sys
    Sys.sleep(1); // wait a few moments of margin to process.
    // Exit the game. Since it threw an error, we use a non-zero exit code.
    openfl.Lib.application.window.close();
    #end
  }

  static function onCriticalError(message:String):Void
  {
    try
    {
      criticalErrorSignal.dispatch(message);

      #if sys
      logErrorMessage(message, true);
      #end

      displayErrorMessage(message);
    }
    catch (e:Dynamic)
    {
      trace('处理崩溃时又出错了：$e');

      trace('原始报错：$message');
    }

    #if sys
    Sys.sleep(1); // wait a few moments of margin to process.
    // Exit the game. Since it threw an error, we use a non-zero exit code.
    openfl.Lib.application.window.close();
    #end
  }

  static function displayError(error:UncaughtErrorEvent):Void
  {
    displayErrorMessage(generateErrorMessage(error));
  }

  static function displayErrorMessage(message:String):Void
  {
    // 弹窗给玩家看，所以标题和第一行都走中文；完整堆栈仍然原样留在崩溃日志里。
    funkin.util.WindowUtil.showError('程序崩溃', ErrorText.summarize(message) + '\n\n详细堆栈已写入 logs 目录下的崩溃日志。');
  }

  #if sys
  static function logError(error:UncaughtErrorEvent):Void
  {
    logErrorMessage(generateErrorMessage(error));
  }

  static function logErrorMessage(message:String, critical:Bool = false):Void
  {
    // The crash handler runs on the way out of a dying process; if writing the report fails there
    // is nothing left to report it to, so swallow the error instead of throwing on top of it.
    try
    {
      FileUtil.createDirIfNotExists(LOG_FOLDER);
      sys.io.File.saveContent('$LOG_FOLDER/crash${critical ? '-critical' : ''}-${DateUtil.generateTimestamp()}.log', buildCrashReport(message));
    }
    catch (e:Dynamic)
    {
      trace('[CrashHandler] 无法把崩溃报告写入 "$LOG_FOLDER"：$e');
    }
  }
  #end

  static function buildCrashReport(message:String):String
  {
    var fullContents:String = '=====================\n';
    fullContents += ' FNF 崩溃报告\n';
    fullContents += '=====================\n';

    fullContents += '\n';

    fullContents += buildSystemInfo();

    fullContents += '\n\n';

    fullContents += '=====================\n';

    fullContents += '\n';

    var currentState:String = '未加载任何 State';
    if (FlxG.game != null && FlxG.state != null)
    {
      var currentStateCls:Null<Class<Dynamic>> = Type.getClass(FlxG.state);
      if (currentStateCls != null)
      {
        currentState = Type.getClassName(currentStateCls) ?? '未加载任何 State';
      }
    }

    fullContents += '崩溃时所在的 State: ${currentState}\n';

    fullContents += '\n';

    fullContents += '=====================\n';

    fullContents += '\n';

    fullContents += 'Haxelib 库: \n';

    for (lib in Constants.LIBRARY_VERSIONS)
    {
      fullContents += '- ${lib}\n';
    }

    fullContents += '\n';

    fullContents += '=====================\n';

    fullContents += '\n';

    fullContents += '已加载模组: \n';

    if (funkin.modding.PolymodHandler.loadedModIds.length == 0)
    {
      fullContents += '（没有加载任何模组）\n';
    }
    else
    {
      for (mod in funkin.modding.PolymodHandler.loadedModIds)
      {
        fullContents += '- ${mod}\n';
      }
    }

    fullContents += '\n';

    fullContents += '=====================\n';

    fullContents += '\n';

    // 报错原文是英文（hxcpp / OpenFL / LuaJIT / Polymod 给的），这里换成中文，
    // 括号里保留原句，方便反馈时对照和搜索。堆栈里的 `in 文件#行号` 保持原样。
    fullContents += ErrorText.localize(message);

    fullContents += '\n';

    fullContents += '=====================\n';

    fullContents += '\n';

    fullContents += '提示：反馈问题时请把 logs 目录下的这个崩溃报告文件一起发给作者。\n';

    fullContents += '\n';

    return fullContents;
  }

  public static function buildSystemInfo():String
  {
    var fullContents = '生成版本: ${Constants.GENERATED_BY}\n';
    fullContents += ' Git 哈希: ${Constants.GIT_HASH}（${Constants.GIT_HAS_LOCAL_CHANGES ? '有本地改动' : '干净'}）\n';
    fullContents += '系统时间: ${DateUtil.generateTimestamp()}\n';
    var driverInfo = FlxG?.stage?.context3D?.driverInfo ?? '（未取到显卡信息）';
    fullContents += '显卡驱动: ${driverInfo}\n';
    #if sys
    fullContents += '平台: ${Sys.systemName()}\n';
    #end
    fullContents += '渲染方式: ${renderMethod()}\n';

    fullContents += '\n';

    fullContents += '=====================\n';

    fullContents += '\n';

    fullContents += MemoryUtil.buildGCInfo();

    return fullContents;
  }

  static function generateErrorMessage(error:UncaughtErrorEvent):String
  {
    var errorMessage:String = "";
    var callStack:Array<haxe.CallStack.StackItem> = haxe.CallStack.exceptionStack(true);

    errorMessage += '${error.error}\n';

    for (stackItem in callStack)
    {
      switch (stackItem)
      {
        case FilePos(innerStackItem, file, line, column):
          errorMessage += ' in ${file}#${line}';
          if (column != null) errorMessage += ':${column}';
        case CFunction:
          errorMessage += '[Function] ';
        case Module(m):
          errorMessage += '[Module(${m})] ';
        case Method(classname, method):
          errorMessage += '[Function(${classname}.${method})] ';
        case LocalFunction(v):
          errorMessage += '[LocalFunction(${v})] ';
      }
      errorMessage += '\n';
    }

    return errorMessage;
  }

  public static function queryStatus():Void
  {
    @:privateAccess
    var currentStatus = Lib.current.stage.__uncaughtErrorEvents.__enabled;
    trace('未捕获异常处理器状态：' + currentStatus);

    #if openfl_enable_handle_error
    trace('编译开关 openfl_enable_handle_error：已启用');
    #else
    trace('编译开关 openfl_enable_handle_error：已禁用');
    #end

    #if openfl_disable_handle_error
    trace('编译开关 openfl_disable_handle_error：已启用');
    #else
    trace('编译开关 openfl_disable_handle_error：已禁用');
    #end
  }

  public static function induceBasicCrash():Void
  {
    throw "这是一个用于测试的未捕获异常示例。";
  }

  public static function induceNullObjectReference():Void
  {
    var obj:Dynamic = null;
    var value = obj.test;
  }

  public static function induceNullObjectReference2():Void
  {
    var obj:Dynamic = null;
    var value = obj.test();
  }

  public static function induceNullObjectReference3():Void
  {
    var obj:Dynamic = null;
    var value = obj();
  }

  static function renderMethod():String
  {
    var outputStr:String = '未知';
    outputStr = try
    {
      switch (FlxG.renderMethod)
      {
        case FlxRenderMethod.DRAW_TILES: 'DRAW_TILES（图块）';
        case FlxRenderMethod.BLITTING: 'BLITTING（位块拷贝）';
        default: '未知';
      }
    }
    catch (e)
    {
      '查询渲染方式时报错：${ErrorText.localize(Std.string(e))}';
    }

    return outputStr;
  }
}
