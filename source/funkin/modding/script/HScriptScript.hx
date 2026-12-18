package funkin.modding.script;

import flixel.FlxG;
import funkin.Paths;
import funkin.play.PlayState;
import hscript.Interp;
import hscript.Parser;
import modformat.HScriptPreprocess;
import funkin.modding.psych.PsychHScript;

/**
 * One Codename Engine style `.hx` script, run through the stock hscript interpreter.
 *
 * A Codename script is not a class: it is a flat list of top-level `function onCreate() {}` /
 * `function onUpdate(elapsed) {}` declarations, and the engine looks each callback up by name.
 * hscript already stores top-level function declarations in `Interp.variables` (it checks
 * `depth == 0` in its `EFunction` case), so the shape maps over cleanly.
 *
 * Two things do not map over, and {@link HScriptPreprocess} fixes both before parsing:
 * `import` is not in the grammar, and a top-level `var` ends up in `locals`, which
 * `Interp.execute` discards. See that module for the details.
 *
 * What a script gets handed is deliberately narrower than Codename's own globals: only classes
 * compiled into this build are seeded, plus the handful of engine entry points that have a direct
 * equivalent. A script reaching for something we do not ship (`new Note(...)`, `StrumLine`) gets a
 * logged error and stops there, rather than silently doing nothing.
 */
@:nullSafety
class HScriptScript
{
  /** The absolute path this script was read from. */
  public final path:String;

  /** The file name, used in log messages. */
  public final fileName:String;

  /** The mod folder the script came from, or `null` for one that sits directly in `mods/`. */
  public final modFolder:Null<String>;

  /** Whether the script must not be called again. */
  public var closed(default, null):Bool = false;

  /** Whether the script failed to compile or threw while running its top level. */
  public var errored(default, null):Bool = false;

  /** The interpreter backing this script. */
  public var interp(default, null):Interp;

  /**
   * Callbacks this script defines, resolved once at load time.
   *
   * Codename looks the name up on every call; caching it here keeps `onUpdate` from doing a map
   * lookup per script per frame, and lets {@link has} answer without touching the interpreter.
   */
  final _callbacks:Map<String, Dynamic> = new Map<String, Dynamic>();

  /** Names of the top-level variables the preprocessor hoisted, for diagnostics. */
  public final globals:Array<String>;

  /**
   * @param path The absolute path, used for logs.
   * @param source The script text.
   * @param modFolder The owning mod, or `null`.
   */
  public function new(path:String, source:String, ?modFolder:String)
  {
    this.path = path;
    this.fileName = haxe.io.Path.withoutDirectory(path);
    this.modFolder = modFolder;

    var prepared:PreparedScript = HScriptPreprocess.prepare(source);
    this.globals = prepared.globals;

    // 用 Psych 的解释器而不是裸 `Interp`：文档承诺「`hxc/` 与 `runHaxeCode` 能用同一套标识符」，
    // 而 `game.notes` / `game.boyfriend` / `game.playerStrums` / `game.variables` 这些 Psych 惯用
    // 属性是 `PsychInterp.get()` 专门补的 —— 裸 `Interp` 会把它们读成 null，随后 `game.boyfriend.x`
    // 当场 Null Object Reference。`gameProvider` 让它不必把构造时那个实例钉死。
    // `PsychInterp` 是 `PsychHScript.hx` 模块里的第二个类，必须写全限定名才能解析
    // （只 import 模块名不会把它的同模块子类型带进作用域）。
    final psychInterp:funkin.modding.psych.PsychHScript.PsychInterp =
      new funkin.modding.psych.PsychHScript.PsychInterp(PlayState.instance);
    psychInterp.gameProvider = function():Null<PlayState> return PlayState.instance;
    interp = psychInterp;
    seed(prepared.imports);

    try
    {
      var parser:Parser = new Parser();
      parser.allowTypes = true;
      parser.allowJSON = true;

      var ast:Null<hscript.Expr> = parser.parseString(rewriteConstructors(prepared.code), fileName);
      if (ast == null) throw 'empty script';
      interp.execute(ast);
    }
    catch (e:Dynamic)
    {
      errored = true;
      HScriptScriptManager.log('$fileName: failed to load - $e');
      ScriptErrorNotifier.reportLoadFailure(path, Std.string(e));
      return;
    }

    cacheCallbacks();
  }

  /**
   * Turn `new Character(x, y, name)` into `makeCharacter(x, y, name)`.
   *
   * hscript's `ENew` goes through `Type.createInstance`, which only accepts a class. Our characters
   * are built from data (`CharacterDataParser`), not by a constructor with Codename's signature, so
   * a seeded `Character` has to be a factory function - and `new <function>` throws
   * `Cannot create instance of ...`, taking the whole `onCreate` down with it.
   *
   * Rewriting the call is what `PsychHScript` already does for `runHaxeCode`, and it has a second
   * benefit: a character name this build does not know returns `null` instead of throwing, so one
   * missing character costs one sprite rather than the rest of the script.
   */
  static function rewriteConstructors(code:String):String
  {
    if (code == null) return '';

    var re:EReg = new EReg("new[ \\t]+(?:Character|Boyfriend)[ \\t]*\\(", "g");
    return re.map(code, function(_:EReg):String return 'makeCharacter(');
  }

  /**
   * Seed the identifiers a Codename script takes for granted.
   *
   * @param imports The class paths the script imported, resolved under their short names.
   */
  function seed(imports:Array<String>):Void
  {
    var v:Map<String, Dynamic> = interp.variables;

    // The live gameplay. Codename exposes it as `state` (and many scripts use `game`), so seed both
    // plus the class itself for the `PlayState.instance` spelling.
    var state:Null<PlayState> = PlayState.instance;
    v.set('game', state);
    v.set('state', state != null ? (state : flixel.FlxState) : FlxG.state);
    v.set('PlayState', PlayState);

    // flixel.
    v.set('FlxG', FlxG);
    v.set('FlxSprite', flixel.FlxSprite);
    v.set('FlxBasic', flixel.FlxBasic);
    v.set('FlxObject', flixel.FlxObject);
    v.set('FlxCamera', flixel.FlxCamera);
    v.set('FlxText', flixel.text.FlxText);
    v.set('FlxSound', flixel.sound.FlxSound);
    v.set('FlxGroup', flixel.group.FlxGroup);
    v.set('FlxTypedGroup', flixel.group.FlxGroup.FlxTypedGroup);
    v.set('FlxSpriteGroup', flixel.group.FlxSpriteGroup);
    v.set('FlxTween', flixel.tweens.FlxTween);
    v.set('FlxTimer', flixel.util.FlxTimer);
    v.set('FlxEase', flixel.tweens.FlxEase);
    v.set('FlxMath', flixel.math.FlxMath);
    // `FlxPoint` and `FlxColor` are abstracts, so neither can be handed over as a value. A script
    // that needs one reaches it through an object (`camera.scroll`, `sprite.color`) instead.

    // `FlxBar` + 8 个方向常量。Psych 把 `LEFT_TO_RIGHT` / `RIGHT_TO_LEFT` / … 当**全局变量**塞进
    // 作用域，模组脚本照抄了这种写法：
    //
    //     actualBar = new FlxBar(0, 0, LEFT_TO_RIGHT, 327.8, 28);
    //
    // 少了这几个标识符，脚本连第一行都过不去（`Unknown variable LEFT_TO_RIGHT`），而这段
    // 通常就在 `onCreatePost` 最前面 —— 整个自定义血条一起丢掉。
    // `FlxBarFillDirection` 是不带构造参数的 enum，值直接取即可。
    v.set('FlxBar', flixel.ui.FlxBar);
    v.set('FlxBarFillDirection', flixel.ui.FlxBar.FlxBarFillDirection);
    v.set('LEFT_TO_RIGHT', flixel.ui.FlxBar.FlxBarFillDirection.LEFT_TO_RIGHT);
    v.set('RIGHT_TO_LEFT', flixel.ui.FlxBar.FlxBarFillDirection.RIGHT_TO_LEFT);
    v.set('TOP_TO_BOTTOM', flixel.ui.FlxBar.FlxBarFillDirection.TOP_TO_BOTTOM);
    v.set('BOTTOM_TO_TOP', flixel.ui.FlxBar.FlxBarFillDirection.BOTTOM_TO_TOP);
    v.set('HORIZONTAL_INSIDE_OUT', flixel.ui.FlxBar.FlxBarFillDirection.HORIZONTAL_INSIDE_OUT);
    v.set('HORIZONTAL_OUTSIDE_IN', flixel.ui.FlxBar.FlxBarFillDirection.HORIZONTAL_OUTSIDE_IN);
    v.set('VERTICAL_INSIDE_OUT', flixel.ui.FlxBar.FlxBarFillDirection.VERTICAL_INSIDE_OUT);
    v.set('VERTICAL_OUTSIDE_IN', flixel.ui.FlxBar.FlxBarFillDirection.VERTICAL_OUTSIDE_IN);

    // The engine's own entry points that have a one-to-one equivalent here.
    v.set('Paths', Paths);
    v.set('Conductor', funkin.Conductor);
    v.set('FunkinSprite', funkin.graphics.FunkinSprite);
    v.set('Character', makeCharacter);
    v.set('Boyfriend', makeCharacter);
    v.set('engine', {
      name: 'Funkin',
      // Scripts probe these to decide whether an API exists; report a Codename-era build number so
      // a `if (engine.build > 2000)` guard takes the modern branch.
      build: 2675,
      commit: ''
    });

    // Standard library - every script assumes these.
    v.set('Math', Math);
    v.set('Std', Std);
    v.set('StringTools', StringTools);
    v.set('Reflect', Reflect);
    v.set('Type', Type);
    v.set('Date', Date);
    v.set('Lambda', Lambda);
    v.set('Json', haxe.Json);
    v.set('Xml', Xml);
    v.set('EReg', EReg);
    v.set('Assets', openfl.utils.Assets);

    // `createGlobalCallback(name, fn)`：Psych 1.0 让 HScript 直接往 Lua 全局注册函数的入口。
    // 模组用它自己实现 `makeVideoSprite` 之类的缺口（Tubbyland 的 `scripts/VideoSprite.hx`）。
    //
    // 这里接受但不覆盖引擎已有的实现：内置 Lua API 是更完整的版本，若让脚本覆盖，
    // 同一个函数会随模组不同而行为不同，排查时无从对照。注册被忽略时记一条明确的日志。
    v.set('createGlobalCallback', Reflect.makeVarArgs(function(args:Array<Dynamic>):Void
    {
      if (args.length < 2) return;
      var callbackName:String = Std.string(args[0]);
      HScriptScriptManager.log('[$fileName] createGlobalCallback("$callbackName") '
        + 'ignored - the engine provides its own Lua API');
    }));

    // Route the script's own logging through our file log, tagged with the file it came from.
    var name:String = fileName;
    v.set('trace', Reflect.makeVarArgs(function(args:Array<Dynamic>):Void {
      var parts:Array<String> = [];
      for (a in args)
        parts.push(Std.string(a));
      HScriptScriptManager.log('[$name] ${parts.join(", ")}');
    }));

    // `import x.y.Z` is stripped by the preprocessor; the class only resolves when this build has
    // it. A mod importing something we do not ship gets `Unknown variable` at the first use, which
    // the log names, instead of a parse failure that hides everything else in the file.
    for (path in imports)
    {
      var cls:Dynamic = Type.resolveClass(path);
      if (cls == null) cls = Type.resolveEnum(path);
      if (cls == null) continue;

      v.set(path.substr(path.lastIndexOf('.') + 1), cls);
    }

    // ---- Codename 的裸函数 ----
    //
    // `add(obj)` / `remove(obj)` / `insert(index, obj)` 是 Codename 脚本把自建精灵挂进场景的
    // 唯一写法（Psych 的 HScript 也把 `add` / `remove` 塞成全局）。`game.add` 在 hxcpp 上
    // 不是可调用引用（`PsychInterp` 里为 `game.insert` 已经踩过这个），所以给独立包装函数。
    v.set('add', Reflect.makeVarArgs(function(args:Array<Dynamic>):Dynamic {
      return stageOp(args, 0);
    }));
    v.set('remove', Reflect.makeVarArgs(function(args:Array<Dynamic>):Dynamic {
      return stageOp(args, 1);
    }));
    v.set('insert', Reflect.makeVarArgs(function(args:Array<Dynamic>):Dynamic {
      return stageOp(args, 2);
    }));

    // ---- Psych `buildSeed()` 的其余标识符 ----
    //
    // `ClientPrefs`（`downScroll` / `keyBinds`）、`setVar` / `getVar`、`ShaderFilter`、
    // `FlxRuntimeShader` 这些都在那边，重复实现没有意义。这里只补**还没有**的键：
    // 本类已有的实现更贴近 Codename，不该被覆盖。
    try
    {
      final psychSeed:Map<String, Dynamic> = funkin.modding.psych.PsychHScript.buildSeed(modFolder, null, PlayState.instance);
      for (key in psychSeed.keys())
      {
        if (!v.exists(key)) v.set(key, psychSeed.get(key));
      }
    }
    catch (e:Dynamic)
    {
      HScriptScriptManager.log('[$fileName] Psych 兼容标识符注入失败：$e');
    }
  }

  /**
   * `add` / `remove` / `insert` 的实现。
   *
   * @param mode 0 = `add(obj)`，1 = `remove(obj)`，2 = `insert(index, obj)`。
   */
  static function stageOp(args:Array<Dynamic>, mode:Int):Dynamic
  {
    final state:Null<PlayState> = PlayState.instance;
    if (state == null || args == null || args.length == 0) return null;

    final obj:Dynamic = mode == 2 ? (args.length > 1 ? args[1] : null) : args[0];
    if (obj == null || !Std.isOfType(obj, flixel.FlxBasic)) return obj;

    final basic:flixel.FlxBasic = cast obj;

    try
    {
      switch (mode)
      {
        case 1:
          state.remove(basic, true);
        case 2:
          final index:Int = Std.int(Math.max(0, Math.min(state.length, toFloat(args[0]))));
          state.insert(index, basic);
        default:
          state.add(basic);
      }
    }
    catch (e:Dynamic)
    {
      HScriptScriptManager.log('舞台操作失败（${Std.string(obj)}）：$e');
    }

    return obj;
  }

  static function toFloat(value:Dynamic):Float
  {
    if (value == null) return 0;
    final n:Null<Float> = Std.parseFloat(Std.string(value));
    return n == null ? 0 : n;
  }

  /**
   * Build the callback lookup once, after the top level has run.
   *
   * Only real functions are kept: a script that also hoists `var onCreate = 0` must not make
   * `has('onCreate')` true, because the dispatcher would then try to call a number.
   */
  function cacheCallbacks():Void
  {
    _callbacks.clear();

    for (name in interp.variables.keys())
    {
      var value:Dynamic = interp.variables.get(name);
      if (value == null) continue;
      if (!Reflect.isFunction(value)) continue;

      _callbacks.set(name, value);
    }
  }

  /** Whether this script implements the named callback. */
  public function has(callback:String):Bool
  {
    return !closed && !errored && _callbacks.exists(callback);
  }

  /**
   * Invoke one callback.
   *
   * hscript 的 `EFunction` 求值出一个**单参数**闭包，实参数组整体当它的唯一形参传进去；
   * 闭包内部再按声明的形参个数分发 —— 多出来的实参被丢掉，少到低于必需个数才抛
   * `Invalid number of parameters`（这是脚本自身写错了，我们照原样报出来，不替它兜）。
   *
   * @return Whatever the callback returned, or `null`.
   */
  public function call(callback:String, args:Array<Dynamic>):Dynamic
  {
    if (closed || errored) return null;

    var fn:Null<Dynamic> = _callbacks.get(callback);
    if (fn == null) return null;

    try
    {
      // hscript 的函数对象是**单参数闭包** `function(args:Array<Dynamic>)`
      // （`hscript.Interp` 的 `case EFunction`），所以整份实参数组要当成**一个**实参传进去。
      //
      // 这里原来是展开传（`Reflect.callMethod(null, fn, args)`），在 hxcpp 下只有**无参**回调
      // 侥幸能过 —— hscript 那边算的是 `(args == null) ? 0 : args.length`，正好等于形参个数 0。
      // 一旦回调带参数（`onUpdate(elapsed)` / `onStepHit(step)` / `onNoteHit(...)`），那个 Float
      // 会被塞进 `Array<Dynamic>` 形参，当场 "Null Object Reference"，整个回调丢失。
      // `PsychHScript.runHaxeCode` 与 `PsychLuaCustomApi.invoke` 一直是打包传的，这里漏了。
      return Reflect.callMethod(null, fn, [args == null ? [] : args]);
    }
    catch (e:Dynamic)
    {
      HScriptScriptManager.log('$fileName.$callback threw: $e');
      ScriptErrorNotifier.reportRuntimeError(fileName, callback, Std.string(e));
      return null;
    }
  }

  /** Stop dispatching to this script. */
  public function close():Void
  {
    closed = true;
    _callbacks.clear();
  }

  /**
   * Codename's `new Character(x, y, name)`.
   *
   * Returns a V-Slice character built from the same name the mod would use, positioned as asked,
   * so `stage.add(bf = new Character(...))` at least produces the right sprite.
   */
  static function makeCharacter(x:Float, y:Float, name:String):Dynamic
  {
    var character:Null<funkin.play.character.BaseCharacter> = funkin.data.character.CharacterData.CharacterDataParser.fetchCharacter(name);
    if (character == null) return null;

    character.x = x;
    character.y = y;
    try
    {
      character.dance();
    }
    catch (e:Dynamic) {}

    return character;
  }
}
