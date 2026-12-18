package funkin.modding.psych;

import haxe.io.Path;
import flixel.addons.display.FlxRuntimeShader;
import flixel.system.FlxAssets.FlxShader;
import openfl.utils.AssetType;
import openfl.utils.Assets;
import funkin.Paths;
import funkin.modding.script.SongScriptPlan;
#if lime
import lime.graphics.opengl.GL;
#end

/**
 * Runtime shaders (`<name>.frag` / `<name>.vert`) shipped by mods.
 *
 * Psych mods put GLSL in a `shaders/` folder and load it from Lua, then attach it to a sprite:
 *
 * ```lua
 * initLuaShader('rain')
 * setSpriteShader('bg', 'rain')
 * setShaderFloat('bg', 'uIntensity', 0.7)
 * ```
 *
 * The files are looked up the way Psych does it (`FunkinLua.initLuaShader`): the current mod first,
 * then the global mods, then the shared `mods/` folder, then the base game's own
 * `assets/shaders/`. Either half may be missing - a shader with only a fragment source is common,
 * and `FlxRuntimeShader` fills in the default vertex shader for it.
 *
 * The sources are cached because a modchart usually attaches the same shader to several sprites,
 * and re-reading a file per sprite would stutter.
 *
 * @see source-p/psychlua/FunkinLua.hx
 */
@:nullSafety
class PsychShader
{
  /**
   * Loaded sources, keyed by shader name, as `[fragment, vertex]`.
   */
  static final cache:Map<String, Array<Null<String>>> = new Map<String, Array<Null<String>>>();

  /**
   * Read a shader from disk.
   *
   * @param name The shader name, which is the file name without the extension.
   * @return Whether the shader exists and can be used.
   */
  public static function load(name:String):Bool
  {
    var key:String = normalise(name);
    if (key.length == 0) return false;

    var cached:Null<Array<Null<String>>> = cache.get(key);
    if (cached != null) return cached[0] != null || cached[1] != null;

    var sources:Null<Array<Null<String>>> = resolve(key);
    if (sources == null)
    {
      trace(' WARNING '.warning() + '[PsychShader] No shaders/$key.frag or shaders/$key.vert found.');
      return false;
    }

    cache.set(key, sources);
    trace('[PsychShader] Loaded shader "$key" (frag: ${sources[0] != null}, vert: ${sources[1] != null})');
    return true;
  }

  /**
   * Whether the shader has been read already.
   */
  public static function isLoaded(name:String):Bool
  {
    var key:String = normalise(name);
    if (key.length == 0) return false;

    var cached:Null<Array<Null<String>>> = cache.get(key);
    return cached != null && (cached[0] != null || cached[1] != null);
  }

  /**
   * 把本曲「脚本选择」里指定的 shader 全部预读一遍。
   *
   * `initLuaShader(name)` 是**按需**加载的：一首歌要是没有任何脚本请求某个名字，那个文件
   * 永远不会被读 —— 玩家在列表里勾了「蓝屏」，进歌没反应，看起来就是「shader 没加载」。
   * 这里在歌曲开始时就把它读进来：读不到的（缺 `.frag`/`.vert`、路径对不上）与编译不了的
   * 都会在日志里指名，而不是安静地什么都不做。
   *
   * 注意「预读」不等于「生效」：Psych 的 shader 必须由脚本挂到具体的对象上
   * （`setSpriteShader('bg', 'blue')`）。这里只是把文件准备好，并让问题可见。
   * 玩家在「脚本选择」里**绑定**过的 shader 走另一条路：`SongShaderBinding` 会把它
   * 直接挂成 `camGame` 的全屏 `ShaderFilter`，不需要任何脚本配合。
   *
   * @return 成功读到源码的数量。
   */
  public static function preloadSelected():Int
  {
    var ok:Int = 0;

    for (name in SongScriptPlan.selectedShaderNames())
    {
      if (load(name))
      {
        ok++;
        continue;
      }

      PsychLuaManager.fileLog(' WARNING '.warning()
        + '[PsychShader] 本曲指定的 "$name" 没能加载：确认这一对 .frag/.vert 存在、里面写了 main()。');
    }

    return ok;
  }

  /**
   * Build a shader to attach to a sprite.
   *
   * Each call returns a fresh instance, because one shader object cannot carry two sprites'
   * uniforms - Psych does the same in `setSpriteShader`.
   *
   * @param name The shader name.
   * @return The shader, or `null` when it could not be found or compiled.
   */
  public static function create(name:String):Null<FlxShader>
  {
    var key:String = normalise(name);
    if (!load(key)) return null;

    return compile(key, cache.get(key));
  }

  /**
   * 按**文件路径**做一个 shader，不经过名字缓存。
   *
   * 「脚本选择」里绑定到画面的 shader 走这条：玩家选的是某个具体文件（可能来自任何模组），
   * 不关心它叫什么、也不该被同名缓存盖掉。
   *
   * @param path `.frag` 或 `.vert` 的绝对路径；另一半到同目录下按同名找。
   * @return 编译好的 shader，读不出 / 编译不了时返回 `null`。
   */
  public static function createFromPath(path:Null<String>):Null<FlxShader>
  {
    if (path == null || path.length == 0) return null;

    final sources:Null<Array<Null<String>>> = readChosen(path);
    if (sources == null) return null;

    return compile(path, sources);
  }

  /**
   * 用**已经读好的**一对源码编译，避免重复读盘。
   *
   * `SongShaderBinding` 先读源码做静态审查，再编译；让它把同一份源码传进来，
   * 而不是靠路径再读一遍（路径大小写 / 模组改名时两次结果可能不一致）。
   */
  public static function createFromSources(label:String, sources:Null<Array<Null<String>>>):Null<FlxShader>
  {
    return compile(label, sources);
  }

  /**
   * 校验并编译一对源码。`label` 只用于日志。
   */
  static function compile(label:String, sources:Null<Array<Null<String>>>):Null<FlxShader>
  {
    if (sources == null) return null;

    // 预校验：openfl 的 Shader 构造在 GLSL 缺 `main` 时输出
    // “Linking fragment stage: Missing entry point”，并直接进 crash handler——
    // 那不是可捕获的 Haxe 异常，所以 try/catch 拦不住。必须在这里拒绝非法源码：
    // 空文件、只有注释/宏声明的文件都不带入口函数，全部按“没有这个 shader”处理。
    var frag:Null<String> = sources[0];
    if (frag != null && !hasEntryPoint(frag))
    {
      trace(' WARNING '.warning() + '[PsychShader] Shader "$label" fragment has no main() entry point; refusing to compile it.');
      return null;
    }

    // ★ GLSL 120 兼容：`uniform float x = 0.0;` 在 openfl 用的 120 里是**语法错误**
    // （`'' : cannot initialize this type of qualifier`）。这个写法在 GLSL 420+ 才合法，
    // 而很多 mod 作者按新版写。这里把初始化器剥掉、把值留下来当默认值填进 uniform ——
    // 语义与高版本完全一致（初始化器本来就是「没 set 时的默认值」）。
    // 例：`YOURSELF/shaders/3D.frag` 的 `uniform float xrot = 0.0;` 不剥就是「一部分 shader 跑不了」。
    // 用局部变量，**不要**原地改 sources：它可能是 `cache` 里那个数组，
    // 改了之后第二次编译看到的已经是剥好的源码，默认值就再也记不下来，
    // uniform 又会变回未定义值（NaN 采样）。
    final uniformDefaults:Map<String, Float> = new Map<String, Float>();
    final fragClean:Null<String> = stripUniformInitialisers(keepOnlyFirstPragmaHeader(sources[0]), uniformDefaults);
    final vertClean:Null<String> = stripUniformInitialisers(keepOnlyFirstPragmaHeader(sources[1]), uniformDefaults);

    var shader:Null<ErrorHandledRuntimeShader> = null;
    try
    {
      // 用 fileLog 而不是 trace：release 构建会 strip 掉 trace，出问题时日志里什么都不剩。
      PsychLuaManager.fileLog('[PsychShader] 编译 "$label"...');
      // 对照 source-p/shaders/ErrorHandledShader.hx：编译失败时吃掉异常、返回 null，
      // 不让半个 program 流到渲染循环里把驱动打挂。
      shader = new ErrorHandledRuntimeShader(label, fragClean, vertClean);
      shader.onError = function(error:Dynamic):Void
      {
        PsychLuaManager.fileLog(' WARNING '.warning() + '[PsychShader] "$label" 编译抛异常：$error');
      };
    }
    catch (e:Dynamic)
    {
      PsychLuaManager.fileLog(' WARNING '.warning() + '[PsychShader] 编译 "$label" 抛异常：$e');
      return null;
    }

    if (shader == null)
    {
      PsychLuaManager.fileLog(' WARNING '.warning() + '[PsychShader] "$label" 编译后是 null。');
      return null;
    }

    // 作者在源码里写的 uniform 默认值（被剥掉的那些），先填进去。
    applyUniformDefaults(shader, uniformDefaults);

    // ★ GL 链接验证（真·编译，不是伪检查）。
    // openfl 的 `__createGLProgram` 在链接失败时只 `Log.error` 仍返回 program：
    // 拿这个无效 program 去全屏绘制 → 驱动挂帧 → Windows TDR「驱动超时」。
    // 所以挂载前必须真的编译一次、查 COMPILE_STATUS / LINK_STATUS，无效就拒绝。
    // 只编译链接、不绘制，不会触发驱动挂帧；用完立刻 delete，不污染 GL 状态。
    //
    // 注意：不要在这里查 `shader.glProgram` —— 那是 openfl 首次渲染时才赋值的，
    // compile 时必然 null（上一版就这么误杀过所有 shader）。必须自己用 GL.context 编译。
    final glError:Null<String> = validateGlsl(shader);
    if (glError != null)
    {
      PsychLuaManager.fileLog(' WARNING '.warning()
        + '[PsychShader] "$label" GLSL 编译/链接失败，拒绝挂载（否则整屏绘制会触发驱动超时）：$glError');
      return null;
    }

    return shader;
  }

  /**
   * 用 `GL.context` 真编译一次展开后的 vertex / fragment，验证能链接。
   *
   * @return null 表示链接成功；否则是给玩家看的错误摘要。
   */
  static function validateGlsl(shader:FlxRuntimeShader):Null<String>
  {
    #if lime
    if (GL.context == null) return null; // 拿不到 GL（如无头/编辑器），放行，交给守卫

    // openfl 会在源码前拼这段 precision 前缀，我们验证时也必须加，否则结果不一致。
    final prefix:String = '#ifdef GL_ES\n'
      + '#ifdef GL_FRAGMENT_PRECISION_HIGH\n'
      + 'precision highp float;\n'
      + '#else\n'
      + 'precision mediump float;\n'
      + '#endif\n'
      + '#endif\n\n';

    final vsSource:String = prefix + shader.glVertexSource;
    final fsSource:String = prefix + shader.glFragmentSource;

    var vs:Dynamic = null;
    var fs:Dynamic = null;
    var prog:Dynamic = null;
    var result:Null<String> = null;

    try
    {
      vs = GL.createShader(GL.VERTEX_SHADER);
      GL.shaderSource(vs, vsSource);
      GL.compileShader(vs);
      if (GL.getShaderParameter(vs, GL.COMPILE_STATUS) == 0)
      {
        final log:String = Std.string(GL.getShaderInfoLog(vs));
        result = '顶点着色器：' + (log.length > 0 ? log : '编译失败');
      }
      else
      {
        fs = GL.createShader(GL.FRAGMENT_SHADER);
        GL.shaderSource(fs, fsSource);
        GL.compileShader(fs);
        if (GL.getShaderParameter(fs, GL.COMPILE_STATUS) == 0)
        {
          final log:String = Std.string(GL.getShaderInfoLog(fs));
          result = '片元着色器：' + (log.length > 0 ? log : '编译失败');
        }
        else
        {
          prog = GL.createProgram();
          GL.attachShader(prog, vs);
          GL.attachShader(prog, fs);
          GL.linkProgram(prog);
          if (GL.getProgramParameter(prog, GL.LINK_STATUS) == 0)
          {
            final log:String = Std.string(GL.getProgramInfoLog(prog));
            result = '链接失败：' + (log.length > 0 ? log : 'program 无效');
          }
        }
      }
    }
    catch (e:Dynamic)
    {
      // 验证本身出错（GL context 状态异常等）时放行：宁可让守卫兜底，也别误杀合法 shader。
      result = null;
    }

    // 释放临时对象，不给 GL 留垃圾。忽略销毁异常。
    try { if (prog != null) GL.deleteProgram(prog); } catch (e:Dynamic) {}
    try { if (vs != null) GL.deleteShader(vs); } catch (e:Dynamic) {}
    try { if (fs != null) GL.deleteShader(fs); } catch (e:Dynamic) {}

    return result;
    #else
    return null;
    #end
  }

  /**
   * 只保留第一处 `#pragma header`，其余注释掉。
   *
   * `FlxRuntimeShader.__processFragmentSource` 用的是 `StringTools.replace`，
   * 会把源码里**所有**这个字面量换成展开后的 header。作者在注释里写一句
   * 「不要删除 `#pragma header`」也会被替换 —— 一大段 uniform 声明就插进了注释行，
   * 后面的 `void main()` 被吞掉，链接时报 `Missing entry point: Each stage requires one entry point`。
   *
   * 真正合法的写法只有文件开头那一处，所以第二处起一律注释掉。
   */
  static function keepOnlyFirstPragmaHeader(source:Null<String>):Null<String>
  {
    if (source == null) return null;

    final marker:String = '#pragma header';
    final first:Int = source.indexOf(marker);
    if (first < 0) return source;

    var at:Int = source.indexOf(marker, first + marker.length);
    if (at < 0) return source;

    final out:StringBuf = new StringBuf();
    var last:Int = 0;
    while (at >= 0)
    {
      out.add(source.substring(last, at));
      out.add('// (repeated pragma header removed)');
      last = at + marker.length;
      at = source.indexOf(marker, last);
    }
    out.add(source.substr(last));
    return out.toString();
  }

  /// `uniform float xrot = 0.0;` —— GLSL 420+ 才允许初始化器，120 里是语法错误。
  /// 只认数值类型：bool 的初始化器极少见，且 openfl 的 bool uniform 期望 `[true]` 不是 `[1.0]`。
  static final UNIFORM_INIT:EReg = ~/uniform\s+((?:(?:lowp|mediump|highp)\s+)?)(float|int|vec2|vec3|vec4|ivec2|ivec3|ivec4)\s+([A-Za-z_]\w*)\s*=\s*([-+]?(?:[0-9]*\.)?[0-9]+(?:[eE][-+]?[0-9]+)?)\s*;/g;

  /**
   * 把 `uniform <type> <name> = <常量>;` 改成 `uniform <type> <name>;`，并记下那个常量。
   *
   * ### 为什么必须做
   *
   * openfl 用 GLSL **1.20** 编译（不写 `#version`），而 1.20 规范里 uniform 变量
   * **不允许**带初始化器。mod 作者按 GLSL 420+ 的习惯写 `uniform float xrot = 0.0;`，
   * 驱动直接报 `'' : cannot initialize this type of qualifier` —— 这就是「一部分 shader
   * 无法运行」里最常见的那一类（`YOURSELF/shaders/3D.frag` 六个 uniform 全这么写）。
   *
   * 剥掉初始化器不改变语义：高版本里它就是「没 set 时的默认值」，
   * 我们把它记进 `defaults`，编译完再填回 uniform，效果完全一致。
   *
   * @param source 原始 GLSL（null 时原样返回）。
   * @param defaults 输出：uniform 名 → 作者写的默认值。
   */
  static function stripUniformInitialisers(source:Null<String>, defaults:Map<String, Float>):Null<String>
  {
    if (source == null) return null;

    final out:StringBuf = new StringBuf();
    var last:Int = 0;
    var start:Int = 0;

    while (UNIFORM_INIT.matchSub(source, start))
    {
      final pos = UNIFORM_INIT.matchedPos();
      out.add(source.substring(last, pos.pos));

      final qualifier:String = UNIFORM_INIT.matched(1);
      final type:String = UNIFORM_INIT.matched(2);
      final name:String = UNIFORM_INIT.matched(3);
      final raw:String = UNIFORM_INIT.matched(4);

      out.add('uniform $qualifier$type $name;');

      final value:Float = Std.parseFloat(raw);
      if (value == value) defaults.set(name, value); // NaN 检查

      last = pos.pos + pos.len;
      start = last;
    }

    out.add(source.substr(last));
    return out.toString();
  }

  /** 把 {@link stripUniformInitialisers} 记下的默认值填进 uniform（`data` 里没有这个名字就跳过）。 */
  static function applyUniformDefaults(shader:FlxRuntimeShader, defaults:Map<String, Float>):Void
  {
    for (name => value in defaults)
    {
      final param:Dynamic = Reflect.field(shader.data, name);
      if (param == null) continue;

      try
      {
        param.value = [value];
      }
      catch (e:Dynamic) {}
    }
  }

  /**
   * Whether a GLSL source declares a `main` entry function.
   *
   * A generous match is fine here: the goal is only to stop sources that provably cannot link
   * (empty files, comment-only files), not to be a GLSL validator.
   */
  static function hasEntryPoint(source:String):Bool
  {
    // 1) 直接写 `void main(...)`：`main(` 才算入口，注释里提到 "main"、变量名带 main 都不算。
    if (~/\bvoid\s+main\s*\(/m.match(source)) return true;

    // 2) Shadertoy 风格：`#define mainImage main` 之后写 `void mainImage()`。
    //    预处理阶段 mainImage 会被替换成 main，最终仍有入口点。
    //    `fnf rescript v-slice/shaders/` 里 static / darkn / chrblur / outline 都是这种写法；
    //    只认 `main(` 会把它们全判成「没有入口」拒掉——那就是「只有一些 shader 能跑」。
    if (~/#define\s+[A-Za-z_]\w*\s+main\b/m.match(source)) return true;

    return false;
  }

  // ---- 静态安全审查 ----

  /**
   * 引擎给「舞台专用」shader 注入的辅助函数与变量。
   *
   * `assets/preload/shaders/rain.frag` 这类文件里写着 `sampleBitmapWorld(wpos)`、
   * `screenToWorld(screenCoord)`、`uScreenResolution`，但 flixel / flixel-addons **都没有**
   * 这些定义 —— 它们是给某个自带注入头的舞台 shader 写的。单独拿来做整屏滤镜只会链接失败。
   */
  static final INJECTED_SYMBOLS:Array<String> = [
    'sampleBitmapWorld',
    'screenToWorld',
    'screenToFrame',
    'worldToScreen',
    'screenCoord',
    'uScreenResolution'
  ];

  /// 整屏滤镜能提供的唯一输入就是画面本身（`#pragma header` 展开的 `openfl_Texture` / `bitmap`）。
  static final SCENE_SAMPLERS:Array<String> = ['openfl_Texture', 'bitmap', 'texture', 'uTexture', 'Source'];

  /**
   * 审查一份 GLSL 会不会把 GPU 拖死，或者本来就挂不上整屏。
   *
   * 这一层存在的理由：玩家在「脚本选择」里选 shader 时看到的是**文件**，不是「这个文件
   * 适不适合当整屏滤镜」。选到一份只能给 sprite 用、甚至根本链接不过的 GLSL，反馈就是
   * 「一选就掉驱动」。所以在把它贴到相机之前，先用静态规则挡一遍。
   *
   * 只做**能确定**的判断，不猜语义 —— 判不了的一律放行，让 GL 自己去报错。
   *
   * @param fragment 片元源码。
   * @return 拒绝的理由（给玩家看的一句话）；`null` 表示可以试。
   */
  public static function audit(fragment:Null<String>):Null<String>
  {
    if (fragment == null) return null;

    // 1) 无界循环。`while` / `do` 的终止条件完全不可静态判断，直接拒。
    //
    // `for` 不在这里拦：桌面 GLSL 4.6（用户机器 AMD 上就是）允许 uniform 做 for 上界，
    // `for(float i=0.; i<10.*AMT; i+=.25)` 这类写法很常见。真正的危险不是「上界是变量」
    // 本身，而是「那个变量没被设值」——这一点由 SongShaderBinding.primeUniforms() 从根上
    // 解决：它把所有声明过的 uniform 都填成有限安全值，所以再大的 `10*AMT` 也是有界的。
    // 这里若再按「上界含标识符」拦截，会把 chrblur 的局部 `float Pi`、GlitchynoC 的
    // `AMT`（已被兜底）等大量安全 shader 误杀，玩家就「选了没反应」。
    if (~/\bwhile\s*\(/m.match(fragment) || ~/\bdo\s*\{/m.match(fragment))
    {
      return '里面写了 while / do 循环（无界循环会让显卡跑不完这一帧，直接触发驱动超时）';
    }

    // 2) 依赖引擎注入的符号：这些名字在 flixel 里不存在，链接必定失败。
    for (symbol in INJECTED_SYMBOLS)
    {
      if (fragment.indexOf(symbol) >= 0) return '依赖引擎注入的 `$symbol`（那份文件是舞台专用的，单独拿来用链接不过）';
    }

    // 3) 额外采样器。整屏滤镜只能把画面绑到 `openfl_Texture` 这一个输入上；
    //    声明了别的 sampler 并且真的在用它，那些 unit 是未初始化的，
    //    部分驱动会读到「采样环」直接挂住。只声明没用的（被 GL 优化掉）不算。
    for (name in declaredSamplers(fragment))
    {
      if (SCENE_SAMPLERS.indexOf(name) >= 0) continue;
      if (countIdentifier(fragment, name) > 1) return '需要额外贴图输入 `$name`（整屏滤镜只能读画面本身，拿不到这张图）';
    }

    return null;
  }

  /** 源码里 `uniform sampler2D <名字>` 声明的采样器名。 */
  static function declaredSamplers(fragment:String):Array<String>
  {
    final result:Array<String> = [];
    final pattern:EReg = ~/uniform\s+(?:lowp\s+|mediump\s+|highp\s+)?sampler(?:2D|Cube)\s+([A-Za-z_]\w*)/g;

    var start:Int = 0;
    while (pattern.matchSub(fragment, start))
    {
      result.push(pattern.matched(1));
      start = pattern.matchedPos().pos + pattern.matchedPos().len;
    }

    return result;
  }

  /** 某个标识符在源码里出现了几次（用来区分「只声明」和「真的在用」）。 */
  static function countIdentifier(source:String, identifier:String):Int
  {
    var count:Int = 0;
    var start:Int = 0;

    while (true)
    {
      final at:Int = source.indexOf(identifier, start);
      if (at < 0) break;

      // 前后必须是词边界，否则 `uTex` 会命中 `uTexture`。
      final afterAt:Int = at + identifier.length;
      final headOk:Bool = at == 0 || !isWordChar(source.charCodeAt(at - 1));
      final tailOk:Bool = afterAt >= source.length || !isWordChar(source.charCodeAt(afterAt));
      if (headOk && tailOk) count++;

      start = afterAt;
    }

    return count;
  }

  static function isWordChar(code:Null<Int>):Bool
  {
    if (code == null) return false;

    return (code >= 97 && code <= 122) // a-z
      || (code >= 65 && code <= 90) // A-Z
      || (code >= 48 && code <= 57) // 0-9
      || code == 95; // _
  }

  /**
   * Forget every loaded shader.
   */
  public static function clear():Void
  {
    cache.clear();
  }

  /**
   * Read the shader's two sources from the mods, falling back to the base game's shaders.
   */
  static function resolve(name:String):Null<Array<Null<String>>>
  {
    // 本曲「脚本选择」指定了同名 shader 的另一个文件（通常是别的模组的版本）。
    // 放在最前面：指定就是要盖过按名字搜索的结果，否则玩家选了半天还是拿到旧的那份。
    final chosen:Null<String> = SongScriptPlan.shaderOverridePath(name);
    if (chosen != null)
    {
      final sources:Null<Array<Null<String>>> = readChosen(chosen);
      if (sources != null)
      {
        trace('[PsychShader] Using song override for "$name": $chosen');
        // 窗口版看不到 stdout：这条必须进日志文件，否则「指定了 shader 却没换」无法排查。
        PsychLuaManager.fileLog('[PsychShader] 本曲指定 "$name" -> $chosen');
        return sources;
      }

      PsychLuaManager.fileLog(' WARNING '.warning() + '[PsychShader] 本曲指定了 "$name" -> $chosen，但那一对 .frag/.vert 读不出来，回退按名字搜索');
    }

    // The shared layout is accepted as well, because a repacked mod may keep `shaders/` under
    // `shared/` exactly like its scripts, which `PsychLuaManager` already looks for.
    var fragment:Null<String> = null;
    var vertex:Null<String> = null;

    // MicroMod 允许用 `project.json` 的 `shaderName` 把目录改名（默认 `shaders`），
    // 所以不能只试一个写死的目录名；`PsychMods` 的搜索路径里已经包含 MicroMod 根。
    for (folder in funkin.modding.micromod.MicroModHandler.folderNames('shaderName', 'shaders', true))
    {
      if (folder == null || folder.length == 0) continue;
      if (fragment == null) fragment = PsychMods.readText('$folder/$name.frag', true);
      if (vertex == null) vertex = PsychMods.readText('$folder/$name.vert', true);
    }

    if (fragment == null) fragment = readBase(Paths.frag(name));
    if (vertex == null) vertex = readBase(Paths.vert(name));

    // 去掉 BOM：记事本 / PowerShell 写出的 GLSL 开头带 U+FEFF，GL 编译器会把它当非法字符，
    // 症状是「Linking fragment stage: Missing entry point」——即使文件里明明写了 main()。
    fragment = stripBom(fragment);
    vertex = stripBom(vertex);

    if (fragment == null && vertex == null) return null;

    return [fragment, vertex];
  }

  /**
   * 读一对源码（`[fragment, vertex]`），公开版：调用方想自己看源码时用
   * （例如 {@link funkin.modding.script.SongShaderBinding} 判断它能不能当全屏滤镜）。
   */
  public static function readPair(path:Null<String>):Null<Array<Null<String>>>
  {
    if (path == null || path.length == 0) return null;
    return readChosen(path);
  }

  /**
   * 读一个被指定的 shader 文件。
   *
   * 传进来的可能只是 `.frag`（最常见）或 `.vert`，另一半到同目录下按同名找：
   * `FlxRuntimeShader` 允许只给一半，另一半用默认实现，但作者把两份并排放的时候不该漏掉。
   */
  static function readChosen(path:String):Null<Array<Null<String>>>
  {
    #if sys
    if (path == null || path.length == 0) return null;

    final stem:String = Path.withoutExtension(path);
    final fragment:Null<String> = readFile('$stem.frag');
    final vertex:Null<String> = readFile('$stem.vert');

    if (fragment == null && vertex == null) return null;
    return [stripBom(fragment), stripBom(vertex)];
    #else
    return null;
    #end
  }

  static function readFile(path:String):Null<String>
  {
    #if sys
    try
    {
      if (path == null || !sys.FileSystem.exists(path) || sys.FileSystem.isDirectory(path)) return null;
      return sys.io.File.getContent(path);
    }
    catch (e:Dynamic)
    {
      return null;
    }
    #else
    return null;
    #end
  }

  static function stripBom(source:Null<String>):Null<String>
  {
    if (source != null && source.length > 0 && source.charCodeAt(0) == 0xFEFF) return source.substr(1);
    return source;
  }

  /**
   * Read one of the base game's own shaders, which live in the packaged `assets/shaders/` folder.
   */
  static function readBase(path:String):Null<String>
  {
    if (path == null || path.length == 0) return null;

    try
    {
      if (!Assets.exists(path, AssetType.TEXT)) return null;
      return Assets.getText(path);
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  static function normalise(name:String):String
  {
    if (name == null) return '';
    return StringTools.trim(name);
  }
}
