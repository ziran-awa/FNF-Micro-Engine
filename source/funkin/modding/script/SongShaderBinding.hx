package funkin.modding.script;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.addons.display.FlxRuntimeShader;
import flixel.system.FlxAssets.FlxShader;
import openfl.filters.BitmapFilter;
import openfl.filters.ShaderFilter;
import funkin.Conductor;
import funkin.modding.psych.PsychLuaManager;
import funkin.modding.psych.PsychShader;

/**
 * 把「本曲脚本选择」里绑定的 shader 贴到游戏画面上。
 *
 * ### 为什么要这一层
 *
 * Psych 的 shader 是**按需**的：`initLuaShader('blue')` 只把文件读进来，真正上屏还得脚本自己
 * `setSpriteShader('bg', 'blue')` 挂到某个 sprite 上。玩家的直觉是「我在列表里选了它就生效」，
 * 所以引擎这边直接接管：绑定的文件编译成 `FlxRuntimeShader`，包一层 `ShaderFilter` 挂到
 * 相机的 `filters` 上——**整屏**过一遍，不依赖任何脚本。
 *
 * ### 挂在哪
 *
 * `camGame`（游戏画面）。不挂 HUD：血条 / 音符上的特效由模组脚本自己 `setSpriteShader` 处理，
 * 这里再糊一层会把 UI 一起染色，读谱会变难。
 *
 * 每帧只喂几个**通用** uniform（`uTime` / `uResolution` 及其常见别名），存在才写：
 * 缺了就让 GLSL 用它自己的默认值，绝不因为少一个名字而每帧刷一条警告。
 * 其余业务 uniform（`uIntensity` 之类）仍归脚本，绑定只是「先让它出现在画面上」。
 *
 * @see SongScriptPlan.setShaderBound
 * @see funkin.play.PlayState
 */
@:nullSafety
class SongShaderBinding
{
  /// 时间类 uniform 的常见写法（Psych / Shadertoy / 手写 GLSL 三种习惯）。
  static final TIME_UNIFORMS:Array<String> = ['uTime', 'time', 'u_time', 'iTime', 'uElapsed'];

  /// 分辨率类 uniform（需要 vec2）。
  static final RESOLUTION_UNIFORMS:Array<String> = ['uResolution', 'resolution', 'iResolution', 'uScreenSize'];

  /// 拍子类 uniform：很多整屏 shader 用它做呼吸/闪烁。
  static final BEAT_UNIFORMS:Array<String> = ['uBeat', 'beat', 'uBeatTime'];

  var camera:Null<FlxCamera> = null;

  /// 我们自己挂上去的 filter，`clear()` 时只摘这些，别人的（淡出 / 震屏）保持原样。
  final filters:Array<ShaderFilter> = [];

  /// 与 `filters` 一一对应，每帧喂 uniform 用。
  final shaders:Array<FlxRuntimeShader> = [];

  /// 可读名字，日志用。
  final labels:Array<String> = [];

  /// 歌曲内累计秒数，给 `uTime`。
  var clock:Float = 0;

  // ---- 崩溃守卫 ----
  //
  // 整屏 shader 有个要命的特点：出问题的时候**游戏已经进不去了**。挂上去 → 驱动超时 →
  // 进程被杀 → 玩家重开游戏 → 又进同一首歌 → 又崩。所以这里做一次「未确认」标记：
  // 挂之前把本次挂的名字写进存档，撑过 1.5 秒才抹掉。下次进歌发现标记还在，就说明
  // 上一局就是崩在这几个 shader 上，先跳过它们，让玩家至少能进歌、能去界面里解绑。

  /// 存档里记「上一局挂了但没撑住」的字段名。
  static final GUARD_FIELD:String = 'songShaderGuard';

  /// 挂上之后要活着跑够这么多帧才算「没问题」（约 1.5 秒 @60fps）。
  static final GUARD_SAFE_FRAMES:Int = 90;

  var guardFrames:Int = 0;

  var guardArmed:Bool = false;

  public function new() {}

  /**
   * 读清单并把绑定好的 shader 挂到相机上。
   *
   * 可以重复调用（重开歌曲会走一遍）：先摘掉上一次挂的，再按当前清单重来，
   * 不会越挂越多。清单里没有绑定 / 全部编译失败时返回 `0`，相机保持原状。
   *
   * @param cam 目标相机，通常是 `PlayState.camGame`。
   * @return 真正挂上去的数量。
   */
  public function apply(cam:Null<FlxCamera>):Int
  {
    clear();

    if (cam == null || !SongScriptPlan.hasBoundShaders()) return 0;

    final bound:Array<String> = SongScriptPlan.boundShaderKeys();
    // 上一局挂上去之后没撑住的那一组。它们写进去之后没被 `clearGuard` 抹掉。
    // 存的是逗号分隔的一串：一次挂了几个就记几个，分不清是哪个的问题就全跳过。
    final suspects:Array<String> = splitGuard(readGuard());

    // 这次**真正**挂上去的 key：守卫只记这些。记全部的话，上次崩的是 A、这次跳过 A 挂了 B，
    // 下次 B 一崩就会把 A 也一起判死。
    final armedKeys:Array<String> = [];

    for (key in bound)
    {
      if (suspects.contains(key.toLowerCase()))
      {
        PsychLuaManager.fileLog(' WARNING '.warning()
          + '[SongShader] ${SongScriptPlan.describeKey(key)} 上一局挂上去之后没撑过 1.5 秒（就是那次驱动超时），本次先跳过它。'
          + ' 想再试一次：去「歌曲脚本」里把它解绑再绑回来。');
        continue;
      }

      final path:Null<String> = SongScriptPlan.resolveKey(key);
      if (path == null)
      {
        PsychLuaManager.fileLog(' WARNING '.warning()
          + '[SongShader] 本曲绑定的 ${SongScriptPlan.describeKey(key)} 找不到了（文件被删 / 模组被停用），跳过。');
        continue;
      }

      final sources:Null<Array<Null<String>>> = PsychShader.readPair(path);
      if (sources == null || (sources[0] == null && sources[1] == null))
      {
        PsychLuaManager.fileLog(' WARNING '.warning()
          + '[SongShader] ${SongScriptPlan.describeKey(key)} 读不到 .frag/.vert 源码（路径：$path），跳过。');
        continue;
      }

      // 静态审查。整屏滤镜是最容易把驱动搞崩的挂法：GLSL 里一个写错的 `while`
      // 就能让单帧超过 Windows 的 TDR 阈值。这些都得在贴到相机**之前**挡掉。
      final problem:Null<String> = PsychShader.audit(sources[0]);
      if (problem != null)
      {
        PsychLuaManager.fileLog(' WARNING '.warning()
          + '[SongShader] ${SongScriptPlan.describeKey(key)} 不能当整屏 shader：$problem。已跳过（不会影响这一局的画面）。');
        continue;
      }

      // 用刚读的源码编译，别再按路径读一遍（大小写 / 模组改名时两次可能不一致）。
      final shader:Null<FlxShader> = PsychShader.createFromSources(path, sources);
      if (shader == null)
      {
        PsychLuaManager.fileLog(' WARNING '.warning()
          + '[SongShader] ${SongScriptPlan.describeKey(key)} 编译不了（源码已读到：frag ${sources[0] != null}, vert ${sources[1] != null}），跳过。');
        continue;
      }

      final runtime:FlxRuntimeShader = cast shader;

      // ★ 关键：这些 .frag 是给 sprite 用的，作者假设 Lua 会调 `setShaderFloat` 设业务参数。
      // 全屏绑定绕过了脚本，openfl 对「没设过的 uniform」根本不上传值，GL 里就是未定义
      // （实测 AMD 上是 0）。`blue.frag` 的 `pixelSize = TextureSize / pix` 于是除零 →
      // NaN 采样坐标 → 驱动挂住整帧 → Windows TDR「驱动程序已停止响应」。
      // 所以挂载前必须把所有非通用 uniform 填成安全值。
      primeUniforms(runtime, sources);

      if (!readsSceneTexture(sources))
      {
        // 全屏滤镜拿到的「源」是相机画面，必须经 `openfl_Texture`（`#pragma header` 里声明）
        // 才能取到。写成自定义 sampler 名的 GLSL 在 sprite 上没事，当滤镜只会是一片黑。
        PsychLuaManager.fileLog(' WARNING '.warning() + '[SongShader] ${SongScriptPlan.describeKey(key)} '
          + '没有用 `#pragma header` / `openfl_Texture` 取画面，全屏挂上去可能只剩一片黑（GLSL 里的 sampler 名对不上）。');
      }

      filters.push(new ShaderFilter(runtime));
      shaders.push(runtime);
      labels.push(SongScriptPlan.describeKey(key));
      armedKeys.push(key);
    }

    if (filters.length == 0) return 0;

    camera = cam;
    // 追加而不是覆盖：相机上可能已经挂着别的系统的 filter（淡出、死亡闪白）。
    final merged:Array<BitmapFilter> = cam.filters == null ? [] : cam.filters.copy();
    for (filter in filters)
      merged.push(filter);

    cam.filters = merged;
    cam.filtersEnabled = true;

    // 先记账再渲染：如果这一帧就把驱动打挂，下一次启动才知道该跳过谁。
    guardArmed = true;
    guardFrames = 0;
    writeGuard(armedKeys.join(','));

    PsychLuaManager.fileLog('[SongShader] 已贴到画面：${labels.join(', ')}（共 ${filters.length} 个）');
    return filters.length;
  }

  /**
   * 每帧喂 uniform。没有绑定任何 shader 时什么都不做。
   */
  public function update(elapsed:Float):Void
  {
    if (shaders.length == 0) return;

    clock += elapsed;

    // 撑够时长就销掉守卫：这几个 shader 至少不会在挂上去的瞬间把驱动打挂。
    if (guardArmed)
    {
      guardFrames++;
      if (guardFrames >= GUARD_SAFE_FRAMES)
      {
        guardArmed = false;
        clearGuard();
      }
    }

    final width:Float = camera == null ? FlxG.width : camera.width;
    final height:Float = camera == null ? FlxG.height : camera.height;

    // 拍数只在歌真的开始之后才有意义（`Conductor` 在进歌前是 0 / 负数）。
    final beat:Float = beatPosition();

    for (shader in shaders)
    {
      for (name in TIME_UNIFORMS)
        setFloat(shader, name, clock);

      for (name in RESOLUTION_UNIFORMS)
        setVec2(shader, name, width, height);

      if (beat >= 0)
      {
        for (name in BEAT_UNIFORMS)
          setFloat(shader, name, beat);
      }
    }
  }

  /**
   * 摘掉自己挂的 filter。相机被销毁（换歌）时不调用也没关系，但还是显式清一下，
   * 免得重开歌曲时旧 shader 一直挂着吃 GPU。
   */
  public function clear():Void
  {
    if (camera != null && camera.filters != null && filters.length > 0)
    {
      final kept:Array<BitmapFilter> = [];
      for (filter in camera.filters)
      {
        if (!filters.contains(cast filter)) kept.push(filter);
      }
      camera.filters = kept.length == 0 ? null : kept;
    }

    camera = null;
    filters.resize(0);
    shaders.resize(0);
    labels.resize(0);
    clock = 0;
    guardArmed = false;
    guardFrames = 0;
  }

  // ---- 崩溃守卫 ----

  /** 把守卫记的 `"a,b"` 拆成 `['a', 'b']`（统一小写、去掉空项）。 */
  static function splitGuard(value:Null<String>):Array<String>
  {
    final result:Array<String> = [];
    if (value == null) return result;

    for (part in value.split(','))
    {
      final trimmed:String = StringTools.trim(part).toLowerCase();
      if (trimmed.length > 0 && result.indexOf(trimmed) < 0) result.push(trimmed);
    }

    return result;
  }

  /**
   * 上一局挂上去之后**没撑下来**的那组 key（逗号分隔），没有就是 `null`。
   *
   * 读存档而不是读文件：`FlxSave.flush()` 是同步落盘的，写在 `apply()` 里、
   * 发生在第一次渲染之前，所以「挂上就崩」这种情况也一定记得住。
   */
  static function readGuard():Null<String>
  {
    try
    {
      if (FlxG.save == null || FlxG.save.data == null) return null;

      final value:Dynamic = Reflect.field(FlxG.save.data, GUARD_FIELD);
      if (value == null) return null;

      final text:String = Std.string(value);
      return text.length == 0 ? null : text;
    }
    catch (e:Dynamic) return null;
  }

  static function writeGuard(value:String):Void
  {
    try
    {
      if (FlxG.save == null || FlxG.save.data == null) return;
      Reflect.setField(FlxG.save.data, GUARD_FIELD, value);
      FlxG.save.flush();
    }
    catch (e:Dynamic)
    {
      PsychLuaManager.fileLog(' WARNING '.warning() + '[SongShader] 写不了存档里的崩溃守卫：$e');
    }
  }

  /**
   * 抹掉守卫记录。
   *
   * 「歌曲脚本」界面在玩家**主动**绑定 / 解绑时会调它：玩家想要的是一次重试，
   * 不该被上一局的记录一直挡着。
   */
  public static function clearGuard():Void
  {
    try
    {
      if (FlxG.save == null || FlxG.save.data == null) return;
      Reflect.setField(FlxG.save.data, GUARD_FIELD, null);
      FlxG.save.flush();
    }
    catch (e:Dynamic) {}
  }

  /** 当前挂着几个。 */
  public function count():Int
  {
    return filters.length;
  }

  /**
   * 给 shader 里所有「业务 uniform」填一个安全值。
   *
   * ### 为什么必须做
   *
   * Psych 的 shader 是给 sprite 用的，作者默认脚本会调 `setShaderFloat('bg','AMT',...)`。
   * 本绑定路径不跑任何脚本，于是 `AMT` / `pix` / `SPEED` 这些 uniform 从没被上传过。
   * openfl 只对 `value != null && value.length >= 长度` 的参数调 `gl.uniform1f`；
   * 没上传的 uniform 在 GL 里是未定义值（AMD 上常为 0）。后果：
   * - `blue.frag`：`pixelSize = TextureSize / pix`，pix=0 → Inf → `floor(uv*Inf)` = NaN
   *   → `flixel_texture2D(bitmap, NaN)` → 驱动挂住整帧 → TDR；
   * - `for(float i=0.; i<10.*AMT; i+=.25)`：上界是未定义值，可能是天文数字。
   *
   * ### 填什么
   *
   * 按源码里 `uniform float X = 默认值;` 的写法取作者给的默认；没有默认值的按名字猜：
   * 循环上界 / 除数类给有限小值，其它给 1。宁可效果弱一点，也绝不能让驱动挂。
   * 已经由 `update()` 每帧喂的通用 uniform（时间/分辨率/拍子）在这里跳过。
   *
   * 只改 float（GLSL 里绝大多数业务参数都是 float）；sampler 由 filter pass 自己绑画面。
   */
  static function primeUniforms(shader:FlxRuntimeShader, sources:Null<Array<Null<String>>>):Void
  {
    if (sources == null) return;

    // 解析 `uniform float NAME = 1.0;` / `uniform int NAME;`，跳过 sampler / vec / mat。
    // int 也要覆盖：桌面 GLSL 允许 `for(int i=0; i<N; i++)`，N 是未设的 int uniform 时
    // 同样会挂住驱动。float 和 int 在 openfl 里都走 ShaderParameter.value。
    final decl:EReg = ~/uniform\s+(?:(?:lowp|mediump|highp)\s+)?(?:float|int)\s+([A-Za-z_]\w*)\s*(?:=\s*([-+0-9.eE]+))?\s*;/g;

    for (source in sources)
    {
      if (source == null) continue;

      var offset:Int = 0;
      while (decl.matchSub(source, offset))
      {
        final name:String = decl.matched(1);
        offset = decl.matchedPos().pos + decl.matchedPos().len;

        // 通用 uniform 交给 update() 每帧喂，别用静态值盖掉。
        if (isCommon(name)) continue;

        final param:Dynamic = Reflect.field(shader.data, name);
        if (param == null) continue; // 被 GL 优化掉了，本来就不存在

        // 有作者写的默认值就用它；没有就按名字给安全值。
        final raw:Null<String> = decl.matched(2);
        final value:Float = raw != null ? safeNumber(Std.parseFloat(raw), defaultFor(name)) : defaultFor(name);

        try
        {
          param.value = [value];
        }
        catch (e:Dynamic) {}
      }
    }
  }

  /** 名字是否由 update() 每帧喂（时间 / 分辨率 / 拍子）。 */
  static function isCommon(name:String):Bool
  {
    for (n in TIME_UNIFORMS) if (n == name) return true;
    for (n in RESOLUTION_UNIFORMS) if (n == name) return true;
    for (n in BEAT_UNIFORMS) if (n == name) return true;
    return false;
  }

  /**
   * 没写默认值的 uniform，按名字给一个安全值。
   *
   * 除数（`pix` / `div` / `scale`）与循环上界（`amt` / `count` / `iterations` / `steps`）
   * 绝不能是 0 或太大：前者除零出 NaN，后者让循环爆炸。统一给有限小值。
   */
  static function defaultFor(name:String):Float
  {
    final lower:String = name.toLowerCase();

    // 循环上界 / 数量：给 1，保证 `10 * AMT` 这种只有 10 次迭代。
    for (token in ['amt', 'amount', 'count', 'iter', 'step', 'layer'])
      if (lower.indexOf(token) >= 0) return 1.0;

    // 除数 / 像素 / 缩放：给 1（除以 1 是安全的恒等）。
    for (token in ['pix', 'div', 'scale', 'freq', 'seed', 'speed'])
      if (lower.indexOf(token) >= 0) return 1.0;

    // 强度 / 透明度 / 混合：0.5 居中，效果可见但不极端。
    for (token in ['strength', 'intensity', 'alpha', 'opacity', 'blur', 'hue', 'amount'])
      if (lower.indexOf(token) >= 0) return 0.5;

    return 0.0;
  }

  static function safeNumber(value:Float, fallback:Float):Float
  {
    return value == value && value != Math.POSITIVE_INFINITY && value != Math.NEGATIVE_INFINITY ? value : fallback;
  }

  /**
   * 这份源码会不会去读画面本身。
   *
   * `#pragma header` 会展开出 `openfl_Texture` / `bitmap` 这些标准采样器；手写 `bitmap` 也算。
   * 判不出来的（纯程序化、完全忽略输入）也让挂 —— 那是作者的决定，只是先留一条日志。
   */
  static function readsSceneTexture(sources:Null<Array<Null<String>>>):Bool
  {
    if (sources == null) return false;

    final fragment:Null<String> = sources[0];
    if (fragment == null) return true; // 只有 vertex：交给 GL 默认，别乱警告

    if (fragment.indexOf('#pragma header') >= 0) return true;
    if (fragment.indexOf('openfl_Texture') >= 0) return true;
    if (fragment.indexOf('bitmap') >= 0) return true;

    return false;
  }

  // ---- uniform ----

  /**
   * 拍数（`Conductor` 的 `currentBeatTime`，带小数）。
   *
   * @return 拍数；歌曲还没开始 / 没有音乐时返回 `-1`，调用方据此跳过。
   */
  static function beatPosition():Float
  {
    final conductor:Null<Conductor> = Conductor.instance;
    if (conductor == null) return -1;

    final beat:Float = conductor.currentBeatTime;
    if (beat != beat) return -1; // NaN
    if (beat <= 0) return -1;

    return beat;
  }

  /**
   * 写一个 float uniform。**不存在就静默跳过** —— 用 `FlxRuntimeShader.setFloat()`
   * 会在每次缺名字时 trace 一条警告，整屏 shader 一帧就刷几十条。
   */
  static function setFloat(shader:FlxRuntimeShader, name:String, value:Float):Void
  {
    final param:Dynamic = Reflect.field(shader.data, name);
    if (param == null) return;
    param.value = [value];
  }

  static function setVec2(shader:FlxRuntimeShader, name:String, x:Float, y:Float):Void
  {
    final param:Dynamic = Reflect.field(shader.data, name);
    if (param == null) return;
    param.value = [x, y];
  }
}
