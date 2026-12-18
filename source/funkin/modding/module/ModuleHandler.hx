package funkin.modding.module;

import funkin.util.SortUtil;
import funkin.modding.events.ScriptEvent.UpdateScriptEvent;
import funkin.modding.events.ScriptEvent;
import funkin.modding.events.ScriptEventDispatcher;
import funkin.modding.module.Module;
import funkin.modding.module.ScriptedModule;
import flixel.FlxG;
import flixel.FlxState;
import flixel.FlxSubState;

/**
 * Utility functions for loading and manipulating active modules.
 */
@:nullSafety
class ModuleHandler
{
  static final moduleCache:Map<String, Module> = new Map<String, Module>();
  static var modulePriorityOrder:Array<String> = [];

  /**
   * Parses and preloads the game's stage data and scripts when the game starts.
   *
   * If you want to force stages to be reloaded, you can just call this function again.
   */
  public static function loadModuleCache():Void
  {
    // Clear any stages that are cached if there were any.
    clearModuleCache();
    trace("[MODULEHANDLER] Loading module cache...");

    var scriptedModuleClassNames:Array<String> = ScriptedModule.listScriptClasses();
    trace(' Instantiating ${scriptedModuleClassNames.length} modules...');
    for (moduleCls in scriptedModuleClassNames)
    {
      var module:Module = ScriptedModule.scriptInit(moduleCls, moduleCls);
      if (module != null)
      {
        trace('   Loaded module: ${moduleCls}');

        // Then store it.
        addToModuleCache(module);
      }
      else
      {
        trace('   Failed to instantiate module: ${moduleCls}');
      }
    }
    reorderModuleCache();

    trace("[MODULEHANDLER] Module cache loaded.");
  }

  public static function buildModuleCallbacks():Void
  {
    FlxG.signals.postStateSwitch.add(onStateSwitchComplete);
  }

  static function onStateSwitchComplete():Void
  {
    callEvent(new StateChangeScriptEvent(STATE_CHANGE_END, FlxG.state, true));
  }

  static function addToModuleCache(module:Module):Void
  {
    moduleCache.set(module.moduleId, module);
  }

  static function reorderModuleCache():Void
  {
    modulePriorityOrder = moduleCache.keys().array();

    modulePriorityOrder.sort(sortByPriority);
  }

  /**
   * Given two module IDs, sort them by priority.
   * @return 1 or -1 depending on which module has a higher priority.
   */
  static function sortByPriority(a:String, b:String):Int
  {
    var aModule:Null<Module> = getModule(a);
    var bModule:Null<Module> = getModule(b);

    if (aModule == null || bModule == null)
    {
      return 0;
    }
    if (aModule.priority != bModule.priority)
    {
      return aModule.priority - bModule.priority;
    }
    else
    {
      return SortUtil.alphabetically(a, b);
    }
  }

  public static function getModule(moduleId:String):Null<Module>
  {
    return moduleCache.get(moduleId);
  }

  public static function activateModule(moduleId:String):Void
  {
    var module:Null<Module> = getModule(moduleId);
    if (module != null)
    {
      module.active = true;
    }
  }

  public static function deactivateModule(moduleId:String):Void
  {
    var module:Null<Module> = getModule(moduleId);
    if (module != null)
    {
      module.active = false;
    }
  }

  /**
   * Clear the module cache, forcing all modules to call shutdown events.
   */
  public static function clearModuleCache():Void
  {
    if (moduleCache != null)
    {
      var event = new ScriptEvent(DESTROY, false);

      // Note: Ignore stopPropagation()
      for (key => value in moduleCache)
      {
        ScriptEventDispatcher.callEvent(value, event);
      }

      moduleCache.clear();
      modulePriorityOrder = [];
    }
  }

  public static function callEvent(event:ScriptEvent):Void
  {
    for (moduleId in modulePriorityOrder)
    {
      var module:Null<Module> = moduleCache.get(moduleId);
      // The module needs to be active to receive events.
      if (module != null && module.active)
      {
        if (module.state != null)
        {
          // 启动阶段会先发一次 `CREATE`（`FunkinPreloader` 的“解析角色与模块”那一步），而那时
          // 游戏还没建 State，`FlxG.state` 是 null。`Type.getClass(null)` 在 hxcpp 下不是返回
          // null，而是直接抛 Null Object Reference —— 只有「模块声明了 state」时这一行才会被
          // 求值，所以只要 mod 里带着绑定 PlayState / FreeplayState 的模块
          // （`scripts/modules/*.hxc` 里的 `super('X', {state: ...})` 这类），开机就会当场崩掉。
          //
          // 更要命的是 `FlxG.state` 本身：它是 `game._state` 的内联取值，而**预加载阶段
          // `FlxG.game` 还是 null**（`FunkinPreloader` 跑得比 FlxGame 挂上舞台更早）。
          // 直接读 `FlxG.state` 不是「拿到 null」，而是 C++ 层解引用空指针 →
          // `Null Object Reference`，堆栈还会指到我这一行（实测 `EIGHTER MIXES` 的
          // `EighterFreeplayMenu` 就是这样在开机第一步崩掉、连主菜单都进不去）。
          // 所以先判 `FlxG.game`，再取 state。
          final currentState:Null<FlxState> = FlxG.game == null ? null : FlxG.state;
          if (currentState == null)
          {
            continue;
          }

          final matchesCurrentState:Bool = Type.getClass(currentState) == module.state;

          if (!matchesCurrentState)
          {
            final subState:Null<FlxSubState> = currentState.subState;
            if (subState == null || Type.getClass(subState) != module.state)
            {
              continue;
            }
          }
        }

        // 单个模组脚本抛异常不该把整个游戏带走（开机阶段尤其致命：连主菜单都进不去）。
        // 这里兜住，把模块停用并留一条 trace —— 之后的事件不再重复抛、也不刷屏。
        try
        {
          ScriptEventDispatcher.callEvent(module, event);
        }
        catch (e:Dynamic)
        {
          module.active = false;
          trace('[ModuleHandler] 模块 "${module.moduleId}" 处理 ${event.type} 时抛异常，已停用：$e');
        }
      }
    }
  }

  public static inline function callOnCreate():Void
  {
    callEvent(new ScriptEvent(CREATE, false));
  }
}
