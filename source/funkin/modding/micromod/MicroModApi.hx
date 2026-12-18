package funkin.modding.micromod;

import haxe.io.Path;

/**
 * MicroMod 的「对外 API」：`api/*.hx` 里顶层定义的函数，注册成**所有模组**的 Lua 都能调用的
 * 全局函数。
 *
 * 每个文件在一个独立 `hscript.Interp` 里求值，文件之间互不污染；但注册出来的函数是全局的：
 * 任何模组的 `scripts/*.lua` / `lua/*.lua` 都能直接调用。
 *
 * **冲突规则**：内置 API 优先。注册发生在 `PsychLuaApi.install()` 的开头，内置函数随后注册并
 * 覆盖同名导出——所以 micromod 永远不可能覆盖引擎内置函数。
 *
 * ```haxe
 * // mods/myMod/api/camera.hx
 * function lockCamToBF(?offsetX:Float = 0) {
 *   var ps = PlayState.instance;           // 每个文件都预置了 PlayState / FlxG
 *   var bf = ps.currentStage.getBoyfriend();
 *   ps.cameraFollowPoint.setPosition(bf.getMidpoint().x + offsetX, bf.getMidpoint().y);
 *   return true;
 * }
 * ```
 *
 * ```lua
 * -- 任何模组的 Lua 里
 * lockCamToBF(80)
 * ```
 */
@:nullSafety
class MicroModApi
{
  /**
   * 已导出的函数：名字 -> (来源文件, hscript 闭包)。
   */
  static final exports:Map<String, {file:String, fn:Dynamic}> = new Map<String, {file:String, fn:Dynamic}>();

  /**
   * 是否已经扫描过 `api/`。每个进程只扫一次（mod 列表运行时不变）。
   */
  static var loadedOnce:Bool = false;

  /**
   * 把导出函数挂进一个 `PsychLuaApi` 实例。
   *
   * 必须在 `registerAll()` **之前**调用：这样内置函数随后注册并覆盖同名导出，保证内置优先。
   *
   * @param api 目标脚本的 API 实例。
   */
  public static function installInto(api:funkin.modding.psych.PsychLuaApi):Void
  {
    if (!loadedOnce)
    {
      loadAll();
      loadedOnce = true;
    }

    for (name in exports.keys())
    {
      // 闭包必须是这里声明的名字，否则 Lua 侧调用时 closure 捕获的 name 全是循环里最后一个。
      final captured:String = name;
      api.registerExternal(captured, function(a0:Dynamic = null, a1:Dynamic = null, a2:Dynamic = null, a3:Dynamic = null,
          a4:Dynamic = null, a5:Dynamic = null, a6:Dynamic = null, a7:Dynamic = null):Dynamic
      {
        var args:Array<Dynamic> = [a0, a1, a2, a3, a4, a5, a6, a7];
        // 尾部的 null 当作「没传」，砍掉再转发。真的想传 null 的模组请把它转成字符串再解析。
        while (args.length > 0 && args[args.length - 1] == null) args.pop();

        return MicroModApi.call(captured, args);
      });
    }
  }

  /**
   * 调用一个导出函数。
   *
   * @param name 函数名。
   * @param args Lua 侧传来的参数。
   * @return 返回值（会由 linc 转回 Lua），失败时返回 `null` 并记录警告。
   */
  public static function call(name:String, args:Array<Dynamic>):Dynamic
  {
    var entry:Null<{file:String, fn:Dynamic}> = exports.get(name);
    if (entry == null) return null;

    try
    {
      return Reflect.callMethod(null, entry.fn, args);
    }
    catch (e:Dynamic)
    {
      trace(' WARNING '.warning() + '[MicroModApi] $name (${entry.file}) failed: $e');
      return null;
    }
  }

  /**
   * 扫描所有 micromod 的 `api/*.hx`，把顶层函数收进 {@link exports}。
   *
   * @param root `mods/` 根目录；省略时自动取。
   */
  public static function loadAll(?root:Null<String> = null):Void
  {
    #if sys
    exports.clear();

    for (modDir in MicroModHandler.rootDirs(root))
    {
      var apiDir:String = Path.join([modDir, 'api']);
      if (!sys.FileSystem.exists(apiDir) || !sys.FileSystem.isDirectory(apiDir)) continue;

      var names:Array<String> = [];
      try
      {
        names = sys.FileSystem.readDirectory(apiDir);
      }
      catch (e:Dynamic)
      {
        continue;
      }

      for (fileName in names)
      {
        if (!fileName.toLowerCase().endsWith('.hx')) continue;

        var path:String = Path.join([apiDir, fileName]);
        try
        {
          var interp:hscript.Interp = new hscript.Interp();
          // 每个文件一个独立解释器：文件之间不共享变量。
          // 预置常用绑定，让导出的函数能碰到游戏对象；更复杂的能力请走 `runHaxeCode` 侧。
          interp.variables.set('PlayState', funkin.play.PlayState);
          interp.variables.set('FlxG', flixel.FlxG);

          var parser:hscript.Parser = new hscript.Parser();
          var ast:Null<hscript.Expr> = parser.parseString(sys.io.File.getContent(path), path);
          if (ast == null) throw 'syntax error';
          interp.execute(ast);

          var added:Int = 0;
          for (fnName in interp.variables.keys())
          {
            var value:Null<Dynamic> = interp.variables.get(fnName);
            if (value == null || !Reflect.isFunction(value)) continue;

            if (exports.exists(fnName))
            {
              trace(' WARNING '.warning() + '[MicroModApi] "$fnName" already exported; keeping the first one.');
              continue;
            }

            exports.set(fnName, {file: fileName, fn: value});
            added++;
          }

          if (added > 0)
          {
            trace('[MicroModApi] ${fileName} -> $added function(s): ' + [for (k in interp.variables.keys()) if (Reflect.isFunction(interp.variables.get(k))) k].join(', '));
          }
        }
        catch (e:Dynamic)
        {
          trace(' WARNING '.warning() + '[MicroModApi] Could not load "$path": $e');
        }
      }
    }
    #end
  }
}
