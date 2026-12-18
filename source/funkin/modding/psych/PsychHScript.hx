package funkin.modding.psych;

import flixel.FlxG;
import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.input.keyboard.FlxKey;
import funkin.Paths;
import funkin.modding.PsychModHandler;
import funkin.play.PlayState;
import funkin.play.character.BaseCharacter;
import flixel.addons.display.FlxRuntimeShader;
import openfl.filters.ShaderFilter;
import hscript.Interp;
import hscript.Parser;

/**
 * Minimal HScript host behind `runHaxeCode`.
 *
 * Psych mods embed Haxe snippets inside Lua (`runHaxeCode([[...]])`) for the things the Lua API
 * does not cover - creating cameras, reading keybinds, touching `FlxG`. This runs those snippets
 * the way Psych's HScript does:
 *
 * - `import x.y.Z;` lines are stripped and the class is seeded under its short name (only classes
 *   compiled into this build resolve; a mod importing a class that does not exist here gets a
 *   logged error, not a crash);
 * - the well-known identifiers Psych exposes are pre-seeded (`game`, `FlxG`, `FlxCamera`,
 *   `ClientPrefs`, `Paths`, `setVar`, ...);
 * - hscript has no `this`, so `this.modFolder` becomes a seeded `__script__` stand-in;
 * - Psych's runtime `new Character(x, y, name)` is routed through V-Slice's own character parser;
 * - every error is logged and the snippet simply aborts - nothing crosses the Lua C boundary.
 */
@:nullSafety
class PsychHScript
{
  /** The mod settings table Psych keeps inside `FlxG.save.data.modSettings`. */
  static var modSettingsMap:Null<Map<String, Map<String, Dynamic>>> = null;

  /**
   * Parse cache, keyed by the raw snippet text.
   *
   * Mods commonly call `runHaxeCode` **every frame** (SpectralAnalyzer visualizers are the
   * classic case). Without a cache each call re-ran two EReg passes over the text, built a fresh
   * `Parser` and re-parsed the whole snippet into a new AST - pure garbage every frame, which
   * hxcpp's GC then collected in periodic multi-second major pauses ("断崖式掉帧"). The cleaned
   * text, the resolved import classes and the AST are all deterministic per snippet, so cache
   * them; only the per-call seed (game, ClientPrefs, ...) is rebuilt below.
   */
  static var _parseCache:Map<String, {cleaned:String, imports:Array<{short:String, cls:Dynamic}>, ast:Null<hscript.Expr>}> = new Map();

  /**
   * 预处理一段 HScript 源码：剥掉 `import`、把 `this` 换成 `__script__`、把 Psych 的
   * `new Character(...)` 换成 `makeCharacter(...)`，再解析成 AST。
   *
   * 结果按源码文本缓存 —— `runHaxeCode` 常被 mod 每帧调用，重复解析会把 hxcpp 的 GC 拖进
   * 周期性停顿（见 {@link _parseCache} 的注释）。抽成 public 是为了让 mod 的
   * `api/*.hx`（{@link PsychLuaCustomApi}）用同一套清洗规则：两边看到的 HScript 方言必须一样，
   * 否则「`runHaxeCode` 里能写的写法，api 文件里不能写」这种差异根本没法向 mod 作者解释。
   *
   * @param code The raw snippet.
   * @param label A name for parse errors (the file name for custom API files).
   * @return The cleaned source, the classes its `import` lines named, and the AST (`null` on a
   *         parse error, which is already logged).
   */
  public static function prepare(code:String, ?label:String = 'runHaxeCode'):{cleaned:String, imports:Array<{short:String, cls:Dynamic}>, ast:Null<hscript.Expr>}
  {
    // UTF-8 BOM 是**最伤**的一种「看不见的错误」：记事本、VS Code「另存为 UTF-8 with BOM」、
    // 各种在线编辑器都会写它，而 hscript 的词法器不认（`Invalid character: '\ufeff'`）。
    // 表现是整份脚本一行都不执行，但文件明明在那儿 —— `microTest` 的 `api/` 与 `hxc/` 全挂
    // 就是这么来的。剥掉它，别的清洗逻辑照旧。
    if (code != null && code.length > 0 && code.charCodeAt(0) == 0xFEFF) code = code.substr(1);

    var cached = _parseCache.get(code);
    if (cached != null) return cached;

    var resolvedImports:Array<{short:String, cls:Dynamic}> = [];

    // 1. Strip `import x.y.Z;` (with optional trailing newline), resolving each class that exists.
    var importRegex:EReg = new EReg("[ \t]*import[ \t]+([A-Za-z0-9_.]+)[ \t]*;[ \t]*\r?\n?", "g");
    // 2. hscript has no `this`; the mod settings snippet reads `this.modFolder`.
    var thisRegex:EReg = new EReg("\\bthis\\b", "g");
    // 2b. 全限定类名（`funkin.play.PlayState.instance`、`flixel.FlxG.save`）→ 短名 + 隐式 import。
    //
    // hscript 的变量解析只认**单段**名字（`Interp.resolve(id)`），所以 `funkin.play.PlayState`
    // 会先在 `funkin` 上抛 `Unknown variable`。Psych 的 HScript 同样只支持 `import`，但 mod
    // 作者（以及 `MICROMOD_GUIDE.md` 的示例）习惯直接写全路径 —— 与其要求他们改写，不如在这
    // 里认下来：能 `Type.resolveClass` 的最长前缀换成短名，剩下的部分（`.instance`）原样保留。
    var qualified:EReg = new EReg("\\b((?:funkin|flixel|openfl|lime|llua|haxe)(?:\\.[A-Za-z_][A-Za-z0-9_]*)+)", "g");

    // 三步改写都是**词法**操作，所以只作用在代码片段上：字符串字面量与注释原样保留，否则
    // `trace('funkin.play.PlayState')` 会被改写成 `trace('PlayState')`，mod 打印出来的东西
    // 和源码里写的不是一回事。见 {@link mapCode}。
    var cleaned:String = mapCode(code, function(segment:String):String {
      var text:String = importRegex.map(segment, function(re:EReg):String {
        final path:String = re.matched(1);
        var cls:Null<Dynamic> = Type.resolveClass(path);
        if (cls == null) cls = Type.resolveEnum(path);
        if (cls != null)
        {
          final short:String = path.substr(path.lastIndexOf('.') + 1);
          resolvedImports.push({short: short, cls: cls});
        }
        return '';
      });

      text = thisRegex.map(text, function(_) return '__script__');

      text = qualified.map(text, function(re:EReg):String {
        final full:String = re.matched(1);
        final parts:Array<String> = full.split('.');

        // 从完整路径往短了试：`funkin.play.PlayState` 命中后，`.instance` 留在末尾。
        for (index in 0...parts.length)
        {
          final length:Int = parts.length - index;
          final candidate:String = parts.slice(0, length).join('.');
          var cls:Null<Dynamic> = Type.resolveClass(candidate);
          if (cls == null) cls = Type.resolveEnum(candidate);
          if (cls == null) continue;

          final short:String = parts[length - 1];
          resolvedImports.push({short: short, cls: cls});
          final remainder:String = parts.slice(length).join('.');
          return remainder.length > 0 ? '$short.$remainder' : short;
        }

        return full;
      });

      // 3. Psych's runtime character constructor.
      return StringTools.replace(text, 'new Character(', 'makeCharacter(');
    });

    // 4. Parse once, reuse forever.
    var parser:Parser = new Parser();
    parser.allowTypes = true;
    parser.allowMetadata = false;

    var ast:Null<hscript.Expr> = null;
    try
    {
      ast = parser.parseString(cleaned, label == null ? 'runHaxeCode' : label);
    }
    catch (e:Dynamic)
    {
      PsychLuaManager.fileLog('[HScript] parse error in $label: $e  -- code: ${cleaned.substr(0, 120)}');
    }

    var result = {cleaned: cleaned, imports: resolvedImports, ast: ast};
    _parseCache.set(code, result);
    return result;
  }

  /**
   * 只把「代码片段」交给 `transform`，字符串字面量与注释原样保留。
   *
   * `prepare()` 那三步改写（`import`、`this`、全限定类名）本质是词法替换，直接对整段源码跑正则
   * 会顺手改掉字符串里的文字 —— `trace('funkin.play.PlayState')` 变成 `trace('PlayState')`，
   * 而 `// funkin.modding.psych.PsychMods 的用法` 这类注释也会被当成真的类名去 resolve。这里做
   * 一次最小扫描：单/双引号字符串（认 `\` 转义）、行注释、块注释整段跳出去，其余部分才交给
   * `transform`。
   *
   * 它不是完整的词法器（不认 Haxe 的字符串插值、不认正则），但对 mod 会写的 HScript 足够：
   * 宁可漏掉一种罕见写法，也不要为了完美解析把每次 `runHaxeCode` 变成一次真编译。
   *
   * @param src 原始源码。
   * @param transform 作用于代码片段的改写函数（可以改变长度）。
   * @return 改写后的源码。
   */
  static function mapCode(src:String, transform:String->String):String
  {
    final out:StringBuf = new StringBuf();
    final length:Int = src.length;
    var index:Int = 0;
    var codeStart:Int = 0;

    while (index < length)
    {
      final ch:String = src.charAt(index);
      final next:String = (index + 1 < length) ? src.charAt(index + 1) : '';

      // -1 表示「当前位置不是字面量起点」，正常继续扫。
      var literalEnd:Int = -1;

      if (ch == '/' && next == '/')
      {
        final lineEnd:Int = src.indexOf('\n', index);
        literalEnd = (lineEnd < 0) ? length : lineEnd;
      }
      else if (ch == '/' && next == '*')
      {
        final close:Int = src.indexOf('*/', index + 2);
        literalEnd = (close < 0) ? length : close + 2;
      }
      else if (ch == '"' || ch == '\'')
      {
        // 字符串：一路走到配对的引号（`\` 之后的字符不算结束符）。
        var cursor:Int = index + 1;
        literalEnd = length;
        while (cursor < length)
        {
          final c:String = src.charAt(cursor);
          if (c == '\\')
          {
            cursor += 2;
            continue;
          }
          cursor++;
          if (c == ch)
          {
            literalEnd = cursor;
            break;
          }
        }
      }

      if (literalEnd < 0)
      {
        index++;
        continue;
      }

      // 字面量之前的那一段是代码。
      if (index > codeStart) out.add(transform(src.substring(codeStart, index)));
      out.add(src.substring(index, literalEnd));
      index = literalEnd;
      codeStart = index;
    }

    if (length > codeStart) out.add(transform(src.substring(codeStart, length)));
    return out.toString();
  }

  /**
   * Build the variable table every snippet starts with.
   *
   * Psych hands snippets a fixed set of identifiers (`game`, `FlxG`, `FlxCamera`, `Paths`,
   * `ClientPrefs`, `setVar`/`getVar`, ...). Custom API files get the exact same table, so a mod
   * author can move any `runHaxeCode` body into `api/` without rewriting it.
   *
   * @param modFolder The mod the snippet belongs to (used by `__script__` and `makeCharacter`).
   * @param host The gameplay host, whose `playState()` becomes `game`.
   * @param playState An explicit `game` override; `null` means "ask the host".
   * @param imports The classes resolved from the snippet's `import` lines.
   */
  public static function buildSeed(modFolder:Null<String>, host:Null<PsychLuaHost>, ?playState:Null<PlayState>,
      ?imports:Null<Array<{short:String, cls:Dynamic}>>):Map<String, Dynamic>
  {
    var seed:Map<String, Dynamic> = new Map<String, Dynamic>();

    if (imports != null)
    {
      for (entry in imports)
      {
        if (entry != null) seed.set(entry.short, entry.cls);
      }
    }

    seed.set('__script__', {modFolder: modFolder});
    // Psych's `new Character(x, y, name, ?isPlayer)` is called with 3 OR 4 arguments depending on
    // the mod. hscript invokes seeded functions through `Reflect.callMethod`, which aborts on hxcpp
    // with "Null Object Reference" as soon as the argument count does not match the target's arity.
    // That is exactly why `makeCharacter(0, 0, 'guardian-hill', true)` used to abort lakeside.lua's
    // whole onCreate snippet before `game.variables.set('g2', ch)` ever ran. A var-args wrapper
    // accepts both spellings (and any future extra argument) without dying.
    seed.set('makeCharacter', Reflect.makeVarArgs(function(args:Array<Dynamic>):Dynamic {
      final x:Float = args.length > 0 ? argFloat(args[0]) : 0.0;
      final y:Float = args.length > 1 ? argFloat(args[1]) : 0.0;
      final name:String = args.length > 2 && args[2] != null ? Std.string(args[2]) : '';
      return makeCharacter(x, y, name, modFolder);
    }));

    // 4. The identifiers Psych's HScript hands every snippet.
    final currentState:Null<PlayState> = playState != null ? playState : host?.playState();
    seed.set('game', currentState);
    seed.set('FlxG', FlxG);
    seed.set('FlxCamera', FlxCamera);
    seed.set('FlxSprite', FlxSprite);
    seed.set('FlxText', flixel.text.FlxText);
    seed.set('FlxSound', flixel.sound.FlxSound);
    seed.set('Paths', Paths);
    seed.set('Conductor', funkin.Conductor);
    // `runHaxeCode` snippets build camera/object shaders (`new ShaderFilter(obj.shader)`); the
    // short names must be seeded because the snippet's `import` lines are stripped before parse.
    // `ShaderFilter` is `openfl.filters.ShaderFilter`, `FlxRuntimeShader` is the flixel-addons class.
    seed.set('ShaderFilter', ShaderFilter);
    seed.set('FlxRuntimeShader', FlxRuntimeShader);
    seed.set('setVar', function(name:String, value:Dynamic):Void {
      if (name != null) PsychLuaManager.luaVariables.set(name, value);
    });
    seed.set('getVar', function(name:String):Dynamic {
      return name == null ? null : PsychLuaManager.luaVariables.get(name);
    });
    seed.set('videoCutscene', VideoCutsceneAccess.currentVideo());
    seed.set('getPauseSong', function():Null<String> {
      return null; // V-Slice has no pause music hook; Psych's default is also `null`.
    });
    seed.set('ClientPrefs', clientPrefsShim(currentState));
    seed.set('InputFormatter', {getKeyName: getKeyName});
    // `import psychlua.LuaUtils;` resolves to no class in this build (the compat layer lives under
    // `funkin.modding.psych`), so the short name never gets seeded and stage scripts die on
    // `LuaUtils.getLowestCharacterGroup()`. Only that insertion helper is used in practice.
    seed.set('LuaUtils', {getLowestCharacterGroup: function():Dynamic {
      return lowestCharacterGroup(currentState);
    }});

    // 5. Standard library identifiers scripts take for granted.
    seed.set('Math', Math);
    seed.set('Std', Std);
    seed.set('StringTools', StringTools);
    seed.set('Reflect', Reflect);
    seed.set('Type', Type);
    seed.set('Date', Date);
    seed.set('DateTools', DateTools);
    seed.set('EReg', EReg);
    seed.set('Lambda', Lambda);

    // 6. Psych keeps mod settings in `FlxG.save.data.modSettings` (see settings.lua's
    //    `setModSetting` snippet); make sure the table exists so reads/writes land in flixel's save.
    try
    {
      if (modSettingsMap == null)
      {
        var existing:Dynamic = Reflect.field(FlxG.save.data, 'modSettings');
        modSettingsMap = (existing != null && Std.isOfType(existing, haxe.Constraints.IMap))
          ? cast existing : new Map<String, Map<String, Dynamic>>();
        Reflect.setField(FlxG.save.data, 'modSettings', modSettingsMap);
      }
    }
    catch (e:Dynamic) {}

    return seed;
  }

  public static function run(code:String, modFolder:Null<String>, host:Null<PsychLuaHost>,
      ?extraVars:Dynamic = null, ?callFunction:Null<String> = null, ?callArgs:Null<Array<Dynamic>> = null):Dynamic
  {
    final prepared = prepare(code);
    final cleaned:String = prepared.cleaned;
    final ast:Null<hscript.Expr> = prepared.ast;
    final seed:Map<String, Dynamic> = buildSeed(modFolder, host, null, prepared.imports);
    final playState:Null<PlayState> = cast seed.get('game');

    if (ast == null) return null;

    var interp:Interp = new PsychInterp(playState);
    for (name in seed.keys())
    {
      interp.variables.set(name, seed.get(name));
    }

    // Psych's `runHaxeCode(code, varsToBring, ...)`: the second argument is a Lua table whose
    // keys become HScript variables. Lua tables arrive either as anonymous objects or as Maps.
    if (extraVars != null)
    {
      try
      {
        if (Std.isOfType(extraVars, haxe.Constraints.IMap))
        {
          final table:haxe.Constraints.IMap<Dynamic, Dynamic> = cast extraVars;
          for (key in table.keys())
          {
            interp.variables.set(Std.string(key), table.get(key));
          }
        }
        else
        {
          for (field in Reflect.fields(extraVars))
          {
            interp.variables.set(field, Reflect.field(extraVars, field));
          }
        }
      }
      catch (e:Dynamic)
      {
        PsychLuaManager.fileLog('[HScript] varsToBring failed: $e');
      }
    }

    if (ast == null && callFunction == null) return null;

    try
    {
      var result:Dynamic = ast == null ? null : interp.execute(ast);

      // `funcToRun` calls a function the snippet just defined (`hscript.call(name, args)` in
      // Psych). hscript keeps declared functions in the interpreter's variable table.
      if (callFunction != null && callFunction.length > 0)
      {
        final fn:Null<Dynamic> = interp.variables.get(callFunction);
        if (fn != null && Reflect.isFunction(fn))
        {
          try
          {
            return Reflect.callMethod(null, fn, callArgs == null ? [] : callArgs);
          }
          catch (callError:Dynamic)
          {
            PsychLuaManager.fileLog('[HScript] call "$callFunction" failed: $callError');
          }
        }
      }
      return result;
    }
    catch (e:Dynamic)
    {
      PsychLuaManager.fileLog('[HScript] error: $e  -- code: ${cleaned.substr(0, 160)}');
      return null;
    }
  }

  /**
   * The saved value a snippet wrote into `FlxG.save.data.modSettings`, or `null`.
   */
  public static function savedModSetting(modName:String, saveTag:String):Dynamic
  {
    if (modSettingsMap == null) return null;
    var perMod:Null<Map<String, Dynamic>> = modSettingsMap.get(modName);
    return perMod == null ? null : perMod.get(saveTag);
  }

  /**
   * Psych's runtime `new Character(x, y, name)` routed through V-Slice's own character parser.
   *
   * Psych mods pass a **bare** character name (`'guardian-hill'`) and rely on the active mod's
   * `characters/` folder. V-Slice only resolves `psych:<mod>/<name>` ids, and `PsychMods.currentMod()`
   * is not guaranteed to be populated yet during `onCreate`, so resolve against the script's own
   * `modFolder` first. `fetchCharacter` can also throw on incomplete mod character data, so every
   * attempt is isolated - a failure must never abort the enclosing Lua callback.
   *
   * When no character can be built, a bare `FlxSprite` is returned instead of `null`: the snippet
   * goes on to read `.x` / `.y` / `.positionArray` and registers the object under a tag. A null tag
   * makes every later `getProperty('<tag>.x')` return nil, which is what flooded psychlua.log with
   * per-frame "attempt to perform arithmetic on a nil value" errors.
   */
  static function makeCharacter(x:Float, y:Float, name:String, ?modFolder:Null<String> = null):Dynamic
  {
    var ids:Array<String> = [];
    if (name != null && name.length > 0) ids.push(name);

    if (modFolder != null && modFolder.length > 0 && name != null && name.length > 0
      && name.indexOf('/') < 0 && !StringTools.startsWith(name, 'psych:'))
    {
      try
      {
        final resolved:String = PsychModHandler.resolvePsychCharacterId(modFolder, name);
        if (resolved != name && !ids.contains(resolved)) ids.push(resolved);
      }
      catch (e:Dynamic) {}
    }

    var character:Null<BaseCharacter> = null;
    for (id in ids)
    {
      try
      {
        character = funkin.data.character.CharacterData.CharacterDataParser.fetchCharacter(id);
      }
      catch (e:Dynamic)
      {
        character = null;
      }
      if (character != null) break;
    }

    // `Dynamic` on purpose: BaseCharacter reaches FlxSprite through Bopper -> StageProp ->
    // FunkinSprite -> FlxAnimate, and we only need x/y/visible here.
    final result:Dynamic = character != null ? character : new FlxSprite(x, y);
    result.x = x;
    result.y = y;
    if (character != null)
    {
      try
      {
        character.dance();
      }
      catch (e:Dynamic) {}
    }
    return result;
  }

  /** Coerce a var-args slot into a coordinate without ever throwing on a non-numeric value. */
  static function argFloat(value:Dynamic):Float
  {
    if (value == null) return 0.0;
    final parsed:Null<Float> = Std.parseFloat(Std.string(value));
    return (parsed == null || Math.isNaN(parsed)) ? 0.0 : parsed;
  }

  /**
   * Stand-in for `LuaUtils.getLowestCharacterGroup()`: the character whose layer a Psych script
   * means when it inserts something "at the characters".
   *
   * Psych hands back one of its sprite groups (`dadGroup` / `boyfriendGroup` / `gfGroup`); scripts
   * only use it as a reference point, either as `game.members.indexOf(...)` or as a z position.
   */
  static function lowestCharacterGroup(playState:Null<PlayState>):Dynamic
  {
    if (playState == null) return null;
    try
    {
      var lowest:Null<funkin.play.character.BaseCharacter> = null;
      for (character in [playState.currentStage?.getGirlfriend(), playState.currentStage?.getDad(), playState.currentStage?.getBoyfriend()])
      {
        if (character == null) continue;
        if (lowest == null || character.zIndex < lowest.zIndex) lowest = character;
      }
      if (lowest != null) return lowest;
    }
    catch (e:Dynamic) {}
    return null;
  }

  /**
   * The `zIndex` of the lowest character on stage, used as the layer an inserted object joins.
   *
   * Falls back to Psych's own character layers (`0`-`2` for GF/Dad/BF in `source-p`) when the stage
   * has no cast, so the value is still below the scenery.
   */
  public static function characterLayerZ(playState:Null<PlayState>):Int
  {
    // `lakeside.lua` 在 **stage 脚本的 onCreate** 里就 `new Character(...)` 再 `game.insert(...)`。
    // 那一刻 PlayState 还没把 bf/dad/gf 挂上舞台，`lowestCharacterGroup()` 返回 null，
    // 于是 zIndex 留在 0 —— 而 lua 背景的 z 是成员序号（lakeside 的沼泽块 z=74..78），
    // 0 意味着「在沼泽底下」，guardian-hill 于是一直不可见。
    // 角色层还没建好时退到 Psych stage 的 dad 层（200）：在沼泽（<100）之上、
    // 脚本自己的黑幕/闪光（>300）之下，正好是 mod 注释里写的「above the swamp, below the darkness」。
    if (playState == null) return DEFAULT_CHARACTER_LAYER;
    try
    {
      final lowest:Dynamic = lowestCharacterGroup(playState);
      if (lowest != null)
      {
        final layer:Int = lowest.zIndex;
        if (layer > 0) return layer;
      }
    }
    catch (e:Dynamic) {}
    return DEFAULT_CHARACTER_LAYER;
  }

  /** Psych stage 里 dad 那一层的 zIndex（`CHARACTER_Z_INDEX_DAD`）。 */
  public static final DEFAULT_CHARACTER_LAYER:Int = 200;

  /**
   * The pieces of Psych's `ClientPrefs` the Show Time! snippets touch: the keybind map (keybind
   * hints on the battle HUD) and `data.gameplaySettings` (the botplay toggle).
   */
  static function clientPrefsShim(playState:Null<PlayState>):Dynamic
  {
    var keyBinds:Map<String, Array<FlxKey>> = new Map<String, Array<FlxKey>>();
    var laneControls:Array<String> = ['note_left', 'note_down', 'note_up', 'note_right'];
    for (lane in 0...4)
    {
      var keys:Null<Array<FlxKey>> = null;
      try
      {
        keys = funkin.PlayerSettings.player1?.controls?.getKeysForAction(cast laneControls[lane]);
      }
      catch (e:Dynamic) {}
      keyBinds.set(laneControls[lane], keys == null || keys.length == 0 ? DEFAULT_LANE_KEYS[lane] : keys);
    }
    for (pair in [['ui_left', 'left'], ['ui_right', 'right'], ['ui_up', 'up'], ['ui_down', 'down'], ['accept', 'accept'], ['back', 'back']])
    {
      var keys:Null<Array<FlxKey>> = null;
      try
      {
        keys = funkin.PlayerSettings.player1?.controls?.getKeysForAction(cast pair[0]);
      }
      catch (e:Dynamic) {}
      if (keys != null && keys.length > 0) keyBinds.set(pair[0], keys);
    }

    var gameplaySettings:Map<String, Bool> = new Map<String, Bool>();
    gameplaySettings.set('botplay', playState?.isBotPlayMode == true);

    // `downScroll` 两处都要有：Psych 0.6 写法是 `ClientPrefs.downScroll`，0.7 起改成
    // `ClientPrefs.data.downScroll`，模组两个年代的都存在（`healthbar.hxs` 用的是前者，
    // 缺了它 `if (ClientPrefs.downScroll)` 读到 null，下落式玩家拿到的是上落式坐标）。
    final downScroll:Bool = funkin.Preferences.downscroll;

    return {
      downScroll: downScroll,
      keyBinds: keyBinds,
      data: {
        downScroll: downScroll,
        gameplaySettings: gameplaySettings
      }
    };
  }

  static final DEFAULT_LANE_KEYS:Array<Array<FlxKey>> = [[FlxKey.LEFT], [FlxKey.DOWN], [FlxKey.UP], [FlxKey.RIGHT]];

  /**
   * Psych's `InputFormatter.getKeyName` - human-readable names for keybind hints.
   */
  static function getKeyName(key:Dynamic):String
  {
    var name:Null<String> = FlxKey.toStringMap.get(cast key);
    if (name == null) return 'NONE';

    // "LEFT" -> "Left", "RSHIFT" -> "RShift", "ZERO" -> "Zero" - Psych's casing.
    return name.charAt(0) + name.substr(1).toLowerCase();
  }
}

/**
 * Narrow static accessor for the video sprite `VideoCutscene` is currently playing, so HScript
 * snippets can run Psych's `if (videoCutscene != null)` check without a cyclic import.
 */
class VideoCutsceneAccess
{
  public static function currentVideo():FlxSprite
  {
    return funkin.play.cutscene.VideoCutscene.currentVideoSprite();
  }
}

/**
 * An hscript interpreter that fixes `game.<property>` field access for `runHaxeCode` snippets.
 *
 * Mods reach the Psych-compat surfaces through plain field syntax (`game.notes.members[1]`,
 * `game.playerStrums.members[7]`, `game.unspawnNotes`). Those fields on `PlayState` are Haxe
 * `get, never` properties, and the hxcpp `Reflect.getProperty` path hscript uses does not
 * dispatch them - the access silently returns `null`, then the next `.members` access dies with
 * `Invalid access to field members` (141 logged errors from one mod session). The override routes
 * the four compat fields through the same cached wrappers the Lua side uses, and lets everything
 * else fall through to the stock interpreter.
 */
class PsychInterp extends hscript.Interp
{
  final gameObj:Null<PlayState>;

  /**
   * 运行时解析 `game` 的备用入口。
   *
   * `game` 在启动阶段是 `null`（没有 `PlayState`），而 mod 的 `api/*.hx` 正是在那时解析的：
   * 构造时拿到的 `null` 不能把 `game` 永久钉死，否则进歌之后 `game.boyfriend` /
   * `game.notes` 这几条专门修的字段访问全都落回 `super.get`（读成 `null`）。
   *
   * 设了 provider 之后 `get()` 每次现取；`game` 变量本身也由调用方在每次 invoke 前刷新
   * （见 `PsychLuaCustomApi.ApiFile.invoke`），两条路径看到的是同一个实例。
   */
  public var gameProvider:Null<Void->Null<PlayState>> = null;

  public function new(gameObj:Null<PlayState>)
  {
    super();
    this.gameObj = gameObj;
  }

  /** The PlayState this interpreter should treat as `game` right now. */
  public function currentGame():Null<PlayState>
  {
    if (gameProvider != null)
    {
      try
      {
        final provided:Null<PlayState> = gameProvider();
        if (provided != null) return provided;
      }
      catch (e:Dynamic) {}
    }
    return gameObj;
  }

  override function get(o:Dynamic, f:String):Dynamic
  {
    // Psych's `Character.positionArray` is the character editor's [Position X, Position Y] pair.
    // V-Slice keeps the same values on `Bopper.globalOffsets`; scripts do `ch.x += ch.positionArray[0]`
    // immediately after constructing a character. Without this, `super.get` returns null and
    // indexing it kills the snippet with a null-object error.
    if (o != null && f == 'positionArray')
    {
      try
      {
        final offsets:Dynamic = Reflect.getProperty(o, 'globalOffsets');
        if (Std.isOfType(offsets, Array)) return offsets;
      }
      catch (e:Dynamic) {}
      return [0.0, 0.0];
    }

    final game:Null<PlayState> = currentGame();
    if (game != null && o == game)
    {
      switch (f)
      {
        case 'notes':
          return game.notes;
        case 'playerStrums':
          return game.playerStrums;
        case 'opponentStrums':
          return game.opponentStrums;
        case 'unspawnNotes':
          return game.unspawnNotes;
        // Psych's `game.boyfriend` / `game.dad` / `game.gf`. V-Slice keeps the cast on the stage
        // (`currentStage.getBoyfriend()`), so the bare fields are null and a snippet such as
        // `o = (tag == 'boyfriend') ? game.boyfriend : game.getLuaObject(tag)` silently skipped its
        // work - `lakeside.lua`'s `clipBelow()` never clipped the drowned Guardian, so he kept
        // drawing above the ground line.
        case 'boyfriend', 'bf', 'player':
          return game.currentStage?.getBoyfriend();
        case 'dad', 'opponent':
          return game.currentStage?.getDad();
        case 'gf', 'girlfriend':
          return game.currentStage?.getGirlfriend();
        // Psych keeps a per-song variable table on PlayState. Lua's `getProperty('g2.x')`,
        // `getLuaObject('g2')` and `getVar` all resolve through `PsychLuaManager.luaVariables`,
        // so route `game.variables` into that same table.
        case 'variables':
          return {
            set: function(name:String, value:Dynamic):Void {
              if (name != null) PsychLuaManager.luaVariables.set(name, value);
            },
            get: function(name:String):Dynamic {
              return name == null ? null : PsychLuaManager.luaVariables.get(name);
            },
            exists: function(name:String):Bool {
              return name != null && PsychLuaManager.luaVariables.exists(name);
            },
            remove: function(name:String):Void {
              if (name != null) PsychLuaManager.luaVariables.remove(name);
            }
          };
        // `game.insert(index, object)` is inherited from FlxState's FlxGroup, which hxcpp's
        // `Reflect.getProperty` does not hand back as a callable method (same "Null Function
        // Pointer" as `game.setOnLuas`). Clamp the index so an unresolved group cannot crash it.
        case 'insert':
          return function(position:Dynamic, object:Dynamic):Dynamic {
            if (object == null) return object;
            try
            {
              if (!Std.isOfType(object, flixel.FlxBasic)) return object;
              final basic:flixel.FlxBasic = cast object;

              // Psych inserts into the same display list the cast lives in: `lakeside.lua` builds
              // `guardian-hill` for its second scene and then layers the swamp's roots around it
              // with `setObjectOrder(tag, getObjectOrder('g2') +/- 1)`. V-Slice keeps the stage in
              // its own group which it re-sorts by `zIndex`, so an inserted sprite left at the
              // default 0 is drawn *under* the scenery (the backdrop swallows it) or, if left on
              // the state, *over* the blackout overlays. Give it the characters' layer instead.
              final stage:Null<funkin.play.stage.Stage> = game.currentStage;
              if (stage != null && Std.isOfType(basic, FlxSprite))
              {
                final sprite:FlxSprite = cast basic;
                if (sprite.zIndex == 0) sprite.zIndex = PsychHScript.characterLayerZ(game);
                final onStage:Bool = stage.members.indexOf(sprite) >= 0;
                if (!onStage)
                {
                  stage.add(sprite);
                  stage.refresh();
                }
                // 一行留证：g2 这类「脚本创建的角色」到底有没有进舞台、落在哪一层。
                // 之前它 z=0 被沼泽背景（z=74..78）盖住，界面上只表现为「角色不显示」。
                PsychLuaManager.fileLog('[HScript] insert ${Type.getClassName(Type.getClass(sprite))} '
                  + 'stage=${onStage ? "already" : "added"} z=${sprite.zIndex} '
                  + 'stageSize=${stage.members.length} visible=${sprite.visible}');
                return object;
              }

              final members:Array<flixel.FlxBasic> = game.members;
              var index:Int = 0;
              final parsed:Null<Int> = Std.parseInt(Std.string(position));
              if (parsed != null) index = parsed;
              if (index < 0 || index > members.length) index = members.length;
              game.insert(index, basic);
            }
            catch (e:Dynamic) {}
            return object;
          };
        // `clipBelow()` in stage scripts reaches script-created objects through this helper.
        case 'getLuaObject':
          return function(name:String):Dynamic {
            return name == null ? null : PsychLuaManager.luaVariables.get(name);
          };
        // Psych's shorthand for publishing a Lua variable from HScript.
        case 'setOnLuas':
          return function(name:String, value:Dynamic):Void {
            if (name != null) PsychLuaManager.luaVariables.set(name, value);
          };
        /**
         * Psych 的 `PlayState.callOnLuas(func, args)`：自定义事件脚本「先切镜头，再通知 modchart」
         * 的标准写法（`bpdyk/custom_events/Force Cam Section.lua`：
         * `game.moveCamera(true,false); game.callOnLuas('onMoveCamera', ['dad']);`）。
         *
         * 走 var-args 包装而不是直接暴露 `PlayState.callOnLuas`：hscript 用
         * `Reflect.callMethod` 调用，hxcpp 下实参个数与形参不符会直接 "Null Object Reference"
         * 崩掉整段片段（`makeCharacter` 那条注释记的是同一个坑），而 mod 传 2 个或 3 个参数
         * 都见过。
         */
        case 'callOnLuas':
          return Reflect.makeVarArgs(function(args:Array<Dynamic>):Dynamic {
            if (args.length == 0 || args[0] == null) return null;
            final callback:String = Std.string(args[0]);
            var callArgs:Array<Dynamic> = [];
            if (args.length > 1 && Std.isOfType(args[1], Array)) callArgs = cast args[1];
            PsychLuaManager.call(callback, callArgs);
            return null;
          });
        default:
      }
    }
    return super.get(o, f);
  }
}
