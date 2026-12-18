package funkin.util;

/**
 * Utilities for working with the garbage collector.
 *
 * HXCPP is built on Immix.
 * HTML5 builds use the browser's built-in mark-and-sweep and JS has no APIs to interact with it.
 * @see https://www.cs.cornell.edu/courses/cs6120/2019fa/blog/immix/
 * @see https://developer.mozilla.org/en-US/docs/Web/JavaScript/Memory_management
 * @see https://betterprogramming.pub/deep-dive-into-garbage-collection-in-javascript-6881610239a
 * @see https://github.com/HaxeFoundation/hxcpp/blob/master/docs/build_xml/Defines.md
 * @see cpp.vm.Gc
 */
@:nullSafety
class MemoryUtil
{
  public static function buildGCInfo():String
  {
    // 崩溃报告是给玩家看的，所以标签一律中文；括号里的 `HXCPP_*` 是编译开关原名，
    // 开发者查文档时要用到，不能省。
    #if cpp
    var result:String = 'HXCPP-Immix（HXCPP 内存池）:';
    result += '\n- 已用内存 (Memory Used): ${cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_USAGE)} 字节';
    result += '\n- 已预留内存 (Memory Reserved): ${cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_RESERVED)} 字节';
    result += '\n- 当前内存池 (Current Pool): ${cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_CURRENT)} 字节';
    result += '\n- 大对象内存池 (Large Pool): ${cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_LARGE)} 字节';
    result += '\n- HXCPP 调试器 (HXCPP_DEBUGGER): ${#if HXCPP_DEBUGGER '已启用' #else '已禁用' #end}';
    result += '\n- 分代 GC (HXCPP_GC_GENERATIONAL): ${#if HXCPP_GC_GENERATIONAL '已启用' #else '已禁用' #end}';
    result += '\n- 移动式 GC (HXCPP_GC_MOVING): ${#if HXCPP_GC_MOVING '已启用' #else '已禁用' #end}';
    result += '\n- 动态尺寸堆 (HXCPP_GC_DYNAMIC_SIZE): ${#if HXCPP_GC_DYNAMIC_SIZE '已启用' #else '已禁用' #end}';
    result += '\n- 大块分配 (HXCPP_GC_BIG_BLOCKS): ${#if HXCPP_GC_BIG_BLOCKS '已启用' #else '已禁用' #end}';
    result += '\n- 调试链接 (HXCPP_DEBUG_LINK): ${#if HXCPP_DEBUG_LINK '已启用' #else '已禁用' #end}';
    result += '\n- 堆栈追踪 (HXCPP_STACK_TRACE): ${#if HXCPP_STACK_TRACE '已启用' #else '已禁用' #end}';
    result += '\n- 堆栈行号 (HXCPP_STACK_LINE): ${#if HXCPP_STACK_LINE '已启用' #else '已禁用' #end}';
    result += '\n- 空指针校验 (HXCPP_CHECK_POINTER): ${#if HXCPP_CHECK_POINTER '已启用' #else '已禁用' #end}';
    result += '\n- 性能分析器 (HXCPP_PROFILER): ${#if HXCPP_PROFILER '已启用' #else '已禁用' #end}';
    result += '\n- 本地遥测 (HXCPP_TELEMETRY): ${#if HXCPP_TELEMETRY '已启用' #else '已禁用' #end}';
    result += '\n- C++11 (HXCPP_CPP11): ${#if HXCPP_CPP11 '已启用' #else '已禁用' #end}';
    result += '\n- 源码注解 (annotate_source): ${#if annotate_source '已启用' #else '已禁用' #end}';
    #elseif js
    var result:String = 'JS-MNS（浏览器 GC）:';
    result += '\n- 已用内存 (Memory Used): ${getGCMemory()} 字节';
    #elseif hl
    var result:String = 'HL-MNNS（HashLink GC）:';
    result += '\n- 已用内存 (Memory Used): ${hl.Gc.stats().currentMemory} 字节';
    result += '\n- 累计分配 (Memory Allocated): ${hl.Gc.stats().totalAllocated} 字节';
    result += '\n- 分配次数 (Allocation Count): ${hl.Gc.stats().allocationCount}';
    #else
    var result:String = '未知的 GC（Unknown GC）';
    #end

    return result;
  }

  public static function supportsTaskMem():Bool
  {
    #if ((cpp && (windows || ios || macos)) || linux || android)
    return true;
    #else
    return false;
    #end
  }

  public static function getTaskMemory():Float
  {
    #if (windows && cpp)
    return funkin.external.windows.WinAPI.getProcessMemoryWorkingSetSize();
    #elseif ((ios || macos) && cpp)
    return funkin.external.apple.MemoryUtil.getCurrentProcessRss();
    #elseif (linux || android)
    try
    {
      #if cpp
      final input:sys.io.FileInput = sys.io.File.read('/proc/${cpp.NativeSys.sys_get_pid()}/status', false);
      #else
      final input:sys.io.FileInput = sys.io.File.read('/proc/self/status', false);
      #end

      final regex:EReg = ~/^VmRSS:\s+(\d+)\s+kB/m;
      var line:String;
      do
      {
        if (input.eof())
        {
          input.close();
          return 0.0;
        }
        line = input.readLine();
      } while (!regex.match(line));

      input.close();

      final kb:Float = Std.parseFloat(regex.matched(1));

      if (!Math.isNaN(kb))
      {
        return kb * 1024.0;
      }
    }
    catch (e:Dynamic)
    {
    }
    #end

    return 0.0;
  }

  public static function supportsGCMem():Bool
  {
    #if !html5
    return true;
    #else
    return false;
    #end
  }

  public static function getGCMemory():Float
  {
    return openfl.system.System.totalMemoryNumber;
  }

  /**
   * Enable garbage collection if it was previously disabled.
   */
  public static function enable():Void
  {
    #if cpp
    cpp.vm.Gc.enable(true);
    #elseif hl
    hl.Gc.enable(true);
    #else
    throw 'Not implemented!';
    #end
  }

  /**
   * Disable garbage collection entirely.
   */
  public static function disable():Void
  {
    #if cpp
    cpp.vm.Gc.enable(false);
    #elseif hl
    hl.Gc.enable(false);
    #else
    throw 'Not implemented!';
    #end
  }

  /**
   * Manually perform garbage collection once.
   * Should only be called from the main thread.
   * @param major `true` to perform major collection, whatever that means.
   */
  public static function collect(major:Bool = false):Void
  {
    #if cpp
    cpp.vm.Gc.run(major);
    #elseif hl
    // Doesn't seem to have just a collect function?
    hl.Gc.major();
    #else
    throw 'Not implemented!';
    #end
  }

  /**
   * Perform major garbage collection repeatedly until less than 16kb of memory is freed in one operation.
   * Should only be called from the main thread.
   *
   * NOTE: This is DIFFERENT from actual compaction,
   */
  public static function compact():Void
  {
    #if cpp
    cpp.vm.Gc.compact();
    #else
    throw 'Not implemented!';
    #end
  }
}
